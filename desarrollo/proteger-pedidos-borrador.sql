-- Borrador: protección de pedidos. Configurar propietaria antes de habilitar el trámite de anulación.
begin;
create schema if not exists ej_control;
revoke all on schema ej_control from public, anon, authenticated;
create table ej_control.propietaria (
 singleton boolean primary key default true check(singleton),
 usuario_id uuid not null
);
alter table ej_control.propietaria enable row level security;
revoke all on ej_control.propietaria from public, anon, authenticated;
-- Sin fila de propietaria al instalar: anulación excepcional deshabilitada para no perder notificaciones.
-- La identidad se registra por un administrador de base de datos tras verificarse.
create table public.ej_notificaciones_propietaria (
 id uuid primary key default gen_random_uuid(),
 destinataria uuid not null,
 actor uuid,
 actor_nombre text not null,
 pedido_id uuid not null references public.pedidos(id),
 pedido_numero text not null,
 tipo text not null check(tipo in ('PEDIDO_NUEVO','PEDIDO_ANULADO')),
 motivo text,
 canal_venta text,
 importe numeric(14,2),
 cliente_nombre text,
 fecha_entrega date,
 creado_en timestamptz not null default now(),
 leida_en timestamptz,
 unique(pedido_id,tipo)
);
alter table public.ej_notificaciones_propietaria enable row level security;
revoke all on public.ej_notificaciones_propietaria from public,anon,authenticated;
grant select,update(leida_en) on public.ej_notificaciones_propietaria to authenticated;
create policy ej_notif_ver on public.ej_notificaciones_propietaria for select to authenticated
 using (destinataria=(select auth.uid()));
create policy ej_notif_leer on public.ej_notificaciones_propietaria for update to authenticated
 using (destinataria=(select auth.uid())) with check (destinataria=(select auth.uid()));
create function ej_control.proteger_pedido() returns trigger
language plpgsql security definer set search_path='' as $$
declare razon text; propietaria uuid; nombre_actor text;
begin
 if tg_op='DELETE' then raise exception 'Los pedidos no se eliminan. Mantener historial.'; end if;
 if new.estado is distinct from old.estado and (new.estado='Cancelado' or old.estado='Cancelado') then
  if old.estado='Cancelado' then raise exception 'Un pedido anulado requiere procedimiento de reversión separado.'; end if;
  select usuario_id into propietaria from ej_control.propietaria where singleton;
  razon:=current_setting('ej.motivo_anulacion',true);
  if auth.uid() is null or not public.is_active_admin() or propietaria is null or length(trim(coalesce(razon,'')))<10 then
   raise exception 'Se requiere personal autorizado, motivo documentado y destinataria de aviso configurada.'; end if;
  if exists(select 1 from public.cobros where pedido_id=old.id) then
   raise exception 'El pedido tiene cobros registrados. Se requiere revisión independiente de caja.'; end if;
  if exists(select 1 from public.cierres_mensuales where periodo=to_char(old.fecha,'YYYY-MM') and estado='Aprobado') then
   raise exception 'El período está cerrado.'; end if;
  insert into public.auditoria(usuario_id,accion,tabla,registro_id,detalle)
  values(auth.uid(),'ANULACION DOCUMENTADA','pedidos',old.id,jsonb_build_object('motivo',razon,'numero',old.numero,'estado_anterior',old.estado));
  select nombre into nombre_actor from public.profiles where id=auth.uid();
  insert into public.ej_notificaciones_propietaria(destinataria,actor,actor_nombre,pedido_id,pedido_numero,tipo,motivo,canal_venta,importe,fecha_entrega)
  values(propietaria,auth.uid(),coalesce(nombre_actor,'Usuario autorizado'),old.id,old.numero,'PEDIDO_ANULADO',razon,old.canal_venta,old.total,old.fecha_entrega);
 end if;
 return new;
end $$;
revoke all on function ej_control.proteger_pedido() from public,anon,authenticated;
create trigger ej_proteger_pedido before delete or update of estado on public.pedidos
for each row execute function ej_control.proteger_pedido();
revoke delete on public.pedidos from anon,authenticated;
-- Permiso adicional se valida en el disparador, no confiando en el frontend.
create function public.ej_anular_pedido_documentado(p_pedido_id uuid,p_motivo text) returns boolean
language plpgsql security invoker set search_path=public,pg_temp as $$
declare ok boolean;
begin
 if auth.uid() is null or not public.is_active_admin() then raise exception 'Sin autorización'; end if;
 if length(trim(coalesce(p_motivo,'')))<10 then raise exception 'Indique el motivo de anulación'; end if;
 perform set_config('ej.motivo_anulacion',trim(p_motivo),true);
 ok:=public.cancelar_pedido(p_pedido_id);
 perform set_config('ej.motivo_anulacion','',true);
 return ok;
end $$;
revoke execute on function public.ej_anular_pedido_documentado(uuid,text) from public,anon,authenticated;
grant execute on function public.ej_anular_pedido_documentado(uuid,text) to authenticated;
-- El disparador diferido lee el pedido FINAL al terminar la transacción, después de las líneas y del total.
-- No se generan avisos retroactivos. Sin destinataria configurada, no altera la operación.
create function ej_control.notificar_pedido_nuevo() returns trigger
language plpgsql security definer set search_path='' as $
declare propietaria uuid; actor_id uuid; nombre_actor text; nombre_cliente text; pedido public.pedidos%rowtype;
begin
 select usuario_id into propietaria from ej_control.propietaria where singleton;
 if propietaria is null then return null; end if;
 select * into pedido from public.pedidos where id=new.id;
 if not found or pedido.estado='Cancelado' then return null; end if;
 actor_id:=coalesce(auth.uid(),pedido.created_by);
 select nombre into nombre_actor from public.profiles where id=actor_id;
 select nombre into nombre_cliente from public.clientes where id=pedido.cliente_id;
 insert into public.ej_notificaciones_propietaria(destinataria,actor,actor_nombre,pedido_id,pedido_numero,tipo,canal_venta,importe,cliente_nombre,fecha_entrega)
 values(propietaria,actor_id,coalesce(nombre_actor,case when lower(coalesce(pedido.canal_venta,'')) in ('web','página web','pagina web') then 'Tienda en línea' else 'Registro del sistema' end),pedido.id,pedido.numero,'PEDIDO_NUEVO',pedido.canal_venta,pedido.total,nombre_cliente,pedido.fecha_entrega)
 on conflict(pedido_id,tipo) do nothing;
 return null;
end $;
revoke all on function ej_control.notificar_pedido_nuevo() from public,anon,authenticated;
create constraint trigger ej_aviso_pedido_nuevo after insert on public.pedidos
deferrable initially deferred for each row execute function ej_control.notificar_pedido_nuevo();
-- No se publican datos al cliente. La política RLS limita el aviso a su destinataria.
commit;
