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
-- Sin fila de propietaria al instalar: anulación excepcional deshabilitada.
-- La identidad se registra por un administrador de base de datos tras verificarse.
create function ej_control.proteger_pedido() returns trigger
language plpgsql security definer set search_path='' as $$
declare razon text; propietaria uuid;
begin
 if tg_op='DELETE' then raise exception 'Los pedidos no se eliminan. Mantener historial.'; end if;
 if new.estado is distinct from old.estado and (new.estado='Cancelado' or old.estado='Cancelado') then
  if old.estado='Cancelado' then raise exception 'Un pedido anulado requiere procedimiento de reversión separado.'; end if;
  select usuario_id into propietaria from ej_control.propietaria where singleton;
  razon:=current_setting('ej.motivo_anulacion',true);
  if auth.uid() is null or propietaria is null or auth.uid() is distinct from propietaria or length(trim(coalesce(razon,'')))<10 then
   raise exception 'Solo la propietaria puede anular con motivo documentado.'; end if;
  if exists(select 1 from public.cobros where pedido_id=old.id) then
   raise exception 'El pedido tiene cobros registrados. Se requiere revisión independiente de caja.'; end if;
  if exists(select 1 from public.cierres_mensuales where periodo=to_char(old.fecha,'YYYY-MM') and estado='Aprobado') then
   raise exception 'El período está cerrado.'; end if;
  insert into public.auditoria(usuario_id,accion,tabla,registro_id,detalle)
  values(auth.uid(),'ANULACION DOCUMENTADA','pedidos',old.id,jsonb_build_object('motivo',razon,'numero',old.numero,'estado_anterior',old.estado));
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
commit;
