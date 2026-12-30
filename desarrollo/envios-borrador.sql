-- Borrador de envíos. Aplicar en entorno de ensayo antes de producción.
begin;
create table public.ej_envios (
 id uuid primary key default gen_random_uuid(),
 pedido_id uuid not null references public.pedidos(id) on delete restrict,
 modalidad text not null check(modalidad in ('retiro','delivery','nacional')),
 estado text not null default 'pendiente' check(estado in ('pendiente','por_cotizar','programado','listo','en_ruta','enviado','entregado','incidencia','anulado')),
 provincia text not null default '',
 distrito text not null default '',
 corregimiento text not null default '',
 direccion text not null default '',
 destinatario text not null default '',
 telefono text not null default '',
 sorpresa boolean not null default false,
 remitente_anonimo boolean not null default false,
 transportista text not null default '',
 servicio_nacional text not null default '' check(servicio_nacional in ('','sucursal')),
 sucursal_id text not null default '',
 sucursal_nombre text not null default '',
 flete_por_cobrar boolean not null default false,
 flete_confirmado boolean not null default false,
 guia text not null default '',
 programado_para timestamptz,
 entregado_en timestamptz,
 tarifa_cliente numeric(12,2) check(tarifa_cliente>=0),
 costo_real numeric(12,2) check(costo_real>=0),
 encargado text not null default '',
 observacion text not null default '',
 creado_por uuid default auth.uid(),
 actualizado_por uuid default auth.uid(),
 creado_en timestamptz not null default now(),
 actualizado_en timestamptz not null default now(),
 check(modalidad<>'retiro' or tarifa_cliente=0),
 check(modalidad<>'delivery' or (provincia='Veraguas' and distrito='Santiago' and corregimiento<>'')),
 check(modalidad<>'nacional' or (transportista in ('Servientrega','Fletes Chavale') and servicio_nacional='sucursal' and sucursal_id<>'' and sucursal_nombre<>'' and provincia<>'' and destinatario<>'' and telefono<>'' and programado_para is null and tarifa_cliente is not null and tarifa_cliente=0 and flete_por_cobrar)),
 check(modalidad<>'nacional' or estado not in ('enviado','entregado') or (flete_confirmado and guia<>'')),
 check(estado<>'enviado' or (modalidad='nacional' and guia<>'')),
 check(estado<>'en_ruta' or modalidad='delivery'),
 check(estado<>'entregado' or entregado_en is not null),
 check(estado not in ('programado','listo','en_ruta','enviado','entregado') or tarifa_cliente is not null)
);
create index ej_envios_pedido_idx on public.ej_envios(pedido_id);
create index ej_envios_estado_fecha_idx on public.ej_envios(estado,programado_para);
alter table public.ej_envios enable row level security;
revoke all on public.ej_envios from public,anon,authenticated;
grant select,insert,update on public.ej_envios to authenticated,service_role;
create policy ej_envios_select on public.ej_envios for select to authenticated using ((select public.is_active_admin()));
create policy ej_envios_insert on public.ej_envios for insert to authenticated with check ((select public.is_active_admin()) and creado_por=(select auth.uid()) and actualizado_por=(select auth.uid()));
create policy ej_envios_update on public.ej_envios for update to authenticated using ((select public.is_active_admin())) with check ((select public.is_active_admin()) and actualizado_por=(select auth.uid()));
create table public.ej_envios_historial (
 id bigint generated always as identity primary key,
 envio_id uuid not null references public.ej_envios(id) on delete restrict,
 estado_anterior text,
 estado_nuevo text not null,
 actor uuid,
 fecha timestamptz not null default now()
);
alter table public.ej_envios_historial enable row level security;
revoke all on public.ej_envios_historial from public,anon,authenticated;
grant select on public.ej_envios_historial to authenticated;
create policy ej_envios_historial_select on public.ej_envios_historial for select to authenticated using ((select public.is_active_admin()));
-- Trigger owner-only history writes, no external execution; no recipient addresses in audit.
create schema if not exists ej_internal;
revoke all on schema ej_internal from public,anon,authenticated;
create function ej_internal.ej_envio_historial() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' then
   if old.pedido_id<>new.pedido_id or old.modalidad<>new.modalidad then raise exception 'No se permite reasignar un envío existente'; end if;
   if old.estado='entregado' or old.estado='anulado' then raise exception 'Envío cerrado; requiere revisión administrativa'; end if;
   if old.estado in ('en_ruta','enviado') and old.tarifa_cliente is distinct from new.tarifa_cliente then raise exception 'No modificar tarifa después del despacho'; end if;
   if old.estado is distinct from new.estado then insert into public.ej_envios_historial(envio_id,estado_anterior,estado_nuevo,actor) values(new.id,old.estado,new.estado,auth.uid()); end if;
 else
   insert into public.ej_envios_historial(envio_id,estado_nuevo,actor) values(new.id,new.estado,auth.uid());
 end if;
 return new;
end $$;
revoke all on function ej_internal.ej_envio_historial() from public,anon,authenticated;
create trigger ej_envio_log after insert or update on public.ej_envios for each row execute function ej_internal.ej_envio_historial();
commit;
