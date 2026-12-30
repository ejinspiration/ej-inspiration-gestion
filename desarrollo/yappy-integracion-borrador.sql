-- BORRADOR: no aplicar hasta probar en un entorno separado.
-- Una intención corresponde a un pedido creado y valorizado en el servidor.
begin;
create table public.ej_yappy_intentos (
  id text primary key default upper(substr(replace(gen_random_uuid()::text,'-',''),1,15)),
  pedido_id uuid not null unique references public.pedidos(id) on delete restrict,
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  monto numeric(12,2) not null check (monto>0),
  estado text not null default 'listo' check (estado in ('listo','iniciando','pendiente','incierto','pagado','rechazado','cancelado','expirado')),
  vence_en timestamptz not null,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  cobro_id uuid unique references public.cobros(id) on delete restrict,
  check (id ~ '^[A-Z0-9]{1,15}$')
);
alter table public.ej_yappy_intentos enable row level security;
revoke all on public.ej_yappy_intentos from public, anon, authenticated;
grant select,insert,update on public.ej_yappy_intentos to service_role;

-- Solo el servidor crea el checkout luego de validar catálogo, disponibilidad y entrega.
-- El token aleatorio de 32 bytes se entrega al cliente; se guarda únicamente su SHA-256.
create function public.ej_yappy_reclamar(p_token_hash text)
returns table (id text,monto numeric) language plpgsql security invoker set search_path='' as $$
begin
 return query update public.ej_yappy_intentos i set estado='iniciando',actualizado_en=now()
 where i.token_hash=p_token_hash and i.estado='listo' and i.vence_en>now()
 and exists (select 1 from public.pedidos p where p.id=i.pedido_id and p.canal_venta in ('Web','Página web') and p.estado not in ('Cancelado','Anulado') and p.total-coalesce((select sum(c.monto) from public.cobros c where c.pedido_id=p.id),0)=i.monto)
 returning i.id,i.monto;
end $$;

-- Solo se invoca después de verificar la firma HMAC del proveedor.
-- Bloquea la intención y registra el cobro y el estado en la misma transacción.
create function public.ej_yappy_notificar(p_id text,p_estado text)
returns boolean language plpgsql security invoker set search_path='' as $$
declare v public.ej_yappy_intentos%rowtype; nuevo uuid;
begin
 if p_estado not in ('E','R','C','X') then return false; end if;
 select * into v from public.ej_yappy_intentos where id=p_id for update;
 if not found or v.estado='listo' then return false; end if;
 if v.estado='pagado' then return true; end if;
 if p_estado='E' then
  insert into public.cobros(pedido_id,fecha,monto,metodo_pago,referencia,observacion)
  values(v.pedido_id,(now() at time zone 'America/Panama')::date,v.monto,'Yappy','YAPPY-WEB-'||v.id,'Confirmación firmada de Yappy; EJ Inspiration Portal Web')
  returning id into nuevo;
  update public.ej_yappy_intentos set estado='pagado',cobro_id=nuevo,actualizado_en=now() where id=v.id;
 elsif v.estado in ('iniciando','pendiente','incierto') then
  update public.ej_yappy_intentos set estado=case p_estado when 'R' then 'rechazado' when 'C' then 'cancelado' else 'expirado' end,actualizado_en=now() where id=v.id;
 end if;
 return true;
end $$;

revoke all on function public.ej_yappy_reclamar(text) from public,anon,authenticated;
revoke all on function public.ej_yappy_notificar(text,text) from public,anon,authenticated;
grant execute on function public.ej_yappy_reclamar(text) to service_role;
grant execute on function public.ej_yappy_notificar(text,text) to service_role;
commit;
