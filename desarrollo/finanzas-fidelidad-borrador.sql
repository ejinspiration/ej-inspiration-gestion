-- EJ Inspiration: propuesta de revisión contable y fidelidad. NO aplicar sin pruebas en una base aislada.
-- No actualiza costos históricos ni emite bonos al instalar. El programa queda apagado.
begin;
alter table public.catalogo_productos add column if not exists ej_costo_unitario_validado numeric(14,4)
  check (ej_costo_unitario_validado >= 0);
alter table public.pedido_detalles add column if not exists ej_costo_validado boolean not null default false;
alter table public.pedidos add column if not exists ej_delivery_cobrado numeric(14,2) not null default 0
  check (ej_delivery_cobrado >= 0);
create table public.ej_revision_costos (
  id uuid primary key default gen_random_uuid(),
  detalle_id uuid not null references public.pedido_detalles(id),
  costo_anterior numeric not null,
  costo_validado numeric not null check(costo_validado >= 0),
  justificacion text not null check(length(trim(justificacion)) >= 8),
  validado_por uuid not null,
  validado_en timestamptz not null default now()
);
create table public.ej_fidelidad_config (
  singleton boolean primary key default true check(singleton),
  activo boolean not null default false,
  inicio timestamptz
);
insert into public.ej_fidelidad_config(singleton,activo) values(true,false);
create table public.ej_fidelidad_sellos (
  pedido_id uuid primary key references public.pedidos(id),
  cliente_id uuid not null references public.clientes(id),
  emitido_en timestamptz not null default now()
);
create table public.ej_fidelidad_bonos (
  id uuid primary key default gen_random_uuid(),
  cliente_id uuid not null references public.clientes(id),
  ciclo integer not null check(ciclo>0),
  monto numeric(14,2) not null default 10 check(monto=10),
  emitido_en timestamptz not null default now(),
  canje_pedido_id uuid unique references public.pedidos(id),
  canjeado_en timestamptz,
  unique(cliente_id,ciclo),
  check((canje_pedido_id is null)=(canjeado_en is null))
);
create index ej_fidelidad_sellos_cliente_idx on public.ej_fidelidad_sellos(cliente_id);
-- RLS restringida a perfiles activos ya autorizados por EJ Gestión.
do $$ declare t text; begin
 foreach t in array array['ej_revision_costos','ej_fidelidad_config','ej_fidelidad_sellos','ej_fidelidad_bonos'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from public, anon, authenticated',t);
  execute format('grant select, insert, update on public.%I to authenticated',t);
  execute format('create policy ej_admin_select on public.%I for select to authenticated using (public.is_active_admin())',t);
  execute format('create policy ej_admin_insert on public.%I for insert to authenticated with check (public.is_active_admin())',t);
  execute format('create policy ej_admin_update on public.%I for update to authenticated using (public.is_active_admin()) with check (public.is_active_admin())',t);
 end loop;
end $$;
-- Una revisión documentada no cambia existencia, precio, cobros ni facturas.
-- El importe es el costo UNITARIO adicional no contabilizado ya como compra directa/gasto.
create function public.ej_revisar_costo_linea(p_detalle uuid,p_costo numeric,p_razon text)
returns void language plpgsql security invoker set search_path=public,pg_temp as $$
declare d public.pedido_detalles%rowtype; o public.pedidos%rowtype;
begin
 if not public.is_active_admin() or auth.uid() is null then raise exception 'Sin autorización'; end if;
 if p_costo is null or p_costo<0 or p_costo>999999999 or length(trim(coalesce(p_razon,'')))<8 then
  raise exception 'Indique costo válido y justificación de al menos 8 caracteres'; end if;
 select * into d from public.pedido_detalles where id=p_detalle for update;
 if not found then raise exception 'Detalle no encontrado'; end if;
 select * into o from public.pedidos where id=d.pedido_id;
 if o.estado='Cancelado' then raise exception 'Pedido cancelado'; end if;
 if exists(select 1 from public.cierres_mensuales c where c.periodo=to_char(o.fecha,'YYYY-MM') and c.estado='Aprobado') then
  raise exception 'Período cerrado: requiere proceso contable separado'; end if;
 insert into public.ej_revision_costos(detalle_id,costo_anterior,costo_validado,justificacion,validado_por)
 values(d.id,d.costo_historico,round(p_costo,4),trim(p_razon),auth.uid());
 update public.pedido_detalles set costo_historico=round(p_costo,4),ej_costo_validado=true where id=d.id;
end $$;
-- Solo inserciones nuevas. No se revaloriza inventario ni se completan históricos.
create function public.ej_costo_nueva_linea() returns trigger language plpgsql security invoker set search_path=public,pg_temp as $$
declare c numeric;
begin
 if new.producto_id is not null then
  new.ej_costo_validado=coalesce(new.costo_historico,0)>0;
 elsif new.catalogo_producto_id is not null then
  select ej_costo_unitario_validado into c from public.catalogo_productos where id=new.catalogo_producto_id;
  if c is not null then new.costo_historico=c; new.ej_costo_validado=true; end if;
 end if;
 return new;
end $$;
create trigger ej_costo_nueva_linea before insert on public.pedido_detalles
 for each row execute function public.ej_costo_nueva_linea();
-- Sincroniza pedidos completamente pagados desde el lanzamiento. El número de pedido es único.
-- Si un sello ya emitido deja de ser elegible, se bloquea el canje para revisión manual.
-- El saldo de sellos no expira. Descontar delivery y descuento antes del umbral.
create function public.ej_sincronizar_fidelidad(p_cliente uuid)
returns jsonb language plpgsql security invoker set search_path=public,pg_temp as $$
declare cfg public.ej_fidelidad_config%rowtype; n integer; invalidos integer; bonos integer; disponibles integer;
begin
 if not public.is_active_admin() or auth.uid() is null then raise exception 'Sin autorización'; end if;
 select * into cfg from public.ej_fidelidad_config where singleton;
 if not cfg.activo or cfg.inicio is null then return jsonb_build_object('activo',false); end if;
 perform 1 from public.clientes where id=p_cliente for update;
 if not found then raise exception 'Cliente no encontrado'; end if;
 insert into public.ej_fidelidad_sellos(pedido_id,cliente_id)
 select o.id,o.cliente_id from public.pedidos o
 where o.cliente_id=p_cliente and o.created_at>=cfg.inicio and o.estado<>'Cancelado'
  and o.total-o.ej_delivery_cobrado>=10
  and coalesce((select sum(c.monto) from public.cobros c where c.pedido_id=o.id),0)>=o.total
 on conflict(pedido_id) do nothing;
 select count(*) into invalidos from public.ej_fidelidad_sellos s join public.pedidos o on o.id=s.pedido_id
 where s.cliente_id=p_cliente and (o.cliente_id is distinct from p_cliente or o.estado='Cancelado' or
 o.total-o.ej_delivery_cobrado<10 or coalesce((select sum(c.monto) from public.cobros c where c.pedido_id=o.id),0)<o.total);
 select count(*) into n from public.ej_fidelidad_sellos where cliente_id=p_cliente;
 if invalidos=0 then
  insert into public.ej_fidelidad_bonos(cliente_id,ciclo)
  select p_cliente,x from generate_series(1,n/6) x on conflict(cliente_id,ciclo) do nothing;
 end if;
 select count(*),count(*) filter(where canje_pedido_id is null) into bonos,disponibles
 from public.ej_fidelidad_bonos where cliente_id=p_cliente;
 return jsonb_build_object('activo',true,'sellos',n,'progreso',n%6,'bonos',bonos,'disponibles',disponibles,'requiere_revision',invalidos>0);
end $$;
-- Canje únicamente sobre pedido propio nuevo, sin pagos, por un bono de 10.
-- No se conecta a checkout ni se permite a clientes anónimos.
create function public.ej_canjear_bono(p_cliente uuid,p_pedido uuid)
returns jsonb language plpgsql security invoker set search_path=public,pg_temp as $$
declare estado jsonb; o public.pedidos%rowtype; b public.ej_fidelidad_bonos%rowtype; cfg public.ej_fidelidad_config%rowtype;
begin
 if not public.is_active_admin() or auth.uid() is null then raise exception 'Sin autorización'; end if;
 estado:=public.ej_sincronizar_fidelidad(p_cliente);
 if not coalesce((estado->>'activo')::boolean,false) or coalesce((estado->>'requiere_revision')::boolean,true) then raise exception 'Fidelidad no activa o requiere revisión'; end if;
 select * into cfg from public.ej_fidelidad_config where singleton;
 select * into o from public.pedidos where id=p_pedido for update;
 if not found or o.cliente_id is distinct from p_cliente or o.estado<>'Pendiente' or o.created_at<cfg.inicio or o.total-o.ej_delivery_cobrado<10 then raise exception 'Pedido no elegible'; end if;
 if exists(select 1 from public.cobros where pedido_id=o.id) then raise exception 'No se puede canjear sobre un pedido con cobros'; end if;
 if exists(select 1 from public.ej_fidelidad_bonos where canje_pedido_id=o.id) then raise exception 'El pedido ya tiene un bono'; end if;
 select * into b from public.ej_fidelidad_bonos where cliente_id=p_cliente and canje_pedido_id is null order by ciclo limit 1 for update;
 if not found then raise exception 'No hay bono disponible'; end if;
 update public.pedidos set descuento=descuento-0+10,total=total-10 where id=o.id;
 update public.ej_fidelidad_bonos set canje_pedido_id=o.id,canjeado_en=now() where id=b.id;
 return jsonb_build_object('bono',b.id,'descuento',10,'nuevo_total',o.total-10);
end $$;
revoke execute on function public.ej_revisar_costo_linea(uuid,numeric,text),public.ej_costo_nueva_linea(),public.ej_sincronizar_fidelidad(uuid),public.ej_canjear_bono(uuid,uuid) from public,anon,authenticated;
grant execute on function public.ej_revisar_costo_linea(uuid,numeric,text),public.ej_costo_nueva_linea(),public.ej_sincronizar_fidelidad(uuid),public.ej_canjear_bono(uuid,uuid) to authenticated;
commit;
