create extension if not exists pg_cron;
create extension if not exists pg_net;
create table public.ej_push_config (
 id integer primary key check(id=1), dispatch_token text not null default (gen_random_uuid()::text||gen_random_uuid()::text), vapid_public text, vapid_private text
);
insert into public.ej_push_config(id) values (1);
create table public.ej_push_devices (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade, endpoint text not null unique, p256dh text not null, auth_key text not null, updated_at timestamptz not null default now()
);
create table public.ej_push_queue (
 id uuid primary key default gen_random_uuid(), device_id uuid not null references public.ej_push_devices(id) on delete cascade,
 title text not null, body text not null, created_at timestamptz not null default now(), next_attempt timestamptz not null default now(),
 attempts integer not null default 0, status text not null default 'pending' check(status in ('pending','sent','failed'))
);
create index ej_push_queue_pending_idx on public.ej_push_queue(next_attempt) where status='pending';
alter table public.ej_push_config enable row level security;
alter table public.ej_push_devices enable row level security;
alter table public.ej_push_queue enable row level security;
revoke all on public.ej_push_config,public.ej_push_devices,public.ej_push_queue from public,anon,authenticated;
grant select,insert,update,delete on public.ej_push_config,public.ej_push_devices,public.ej_push_queue to service_role;
create function public.ej_push_claim() returns setof public.ej_push_queue language sql security invoker set search_path='' as $$
 update public.ej_push_queue q set attempts=q.attempts+1,next_attempt=now()+interval '3 minutes'
 where q.id in (select id from public.ej_push_queue where status='pending' and next_attempt<=now() and attempts<5 order by created_at limit 20 for update skip locked) returning q.*;
$$;
revoke all on function public.ej_push_claim() from public,anon,authenticated;
grant execute on function public.ej_push_claim() to service_role;
create function public.ej_push_order_event() returns trigger language plpgsql security definer set search_path='' as $$
declare v_title text; v_body text; v_num text; v_actor text; v_cancel boolean := false;
begin
 if TG_OP='INSERT' then 
  if new.estado='Cancelado' then return new; end if;
  v_title:='Nuevo pedido'; v_num:=new.numero::text;
 elsif TG_OP='DELETE' then
  if old.estado='Cancelado' then return old; end if;
  v_title:='Pedido eliminado'; v_num:=old.numero::text; v_cancel:=true;
 elsif new.estado='Cancelado' and old.estado is distinct from new.estado then 
  v_title:='Pedido cancelado'; v_num:=new.numero::text; v_cancel:=true;
 else return new;
 end if;
 if v_cancel then
  select nombre into v_actor from public.profiles where id=auth.uid();
 else
  select nombre into v_actor from public.profiles where id=coalesce(new.created_by,auth.uid());
 end if;
 v_body:=left(coalesce(v_num,'Pedido')||case when v_actor is not null then ' · Registrado por '||v_actor else '' end,120);
 if v_cancel then v_body:=left(coalesce(v_num,'Pedido')||case when v_actor is not null then ' · Acción de '||v_actor else '' end,120); end if;
 insert into public.ej_push_queue(device_id,title,body)
 select d.id,v_title,v_body from public.ej_push_devices d join public.profiles p on p.id=d.user_id
 where p.activo and (not v_cancel or lower(trim(p.nombre))='stephany');
 if TG_OP='DELETE' then return old; end if; return new;
 exception when others then
 raise warning 'EJ push queue error: %',SQLSTATE;
 if TG_OP='DELETE' then return old; end if; return new;
end $$;
revoke all on function public.ej_push_order_event() from public,anon,authenticated;
create trigger ej_push_order_notify after insert or update of estado or delete on public.pedidos for each row execute function public.ej_push_order_event();
