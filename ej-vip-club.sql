-- EJ VIP CLUB | migration candidate: apply only after review and staging tests.
-- No existing table, policy, order, or payment is changed.
begin;
create schema ej_vip_private;
revoke all on schema ej_vip_private from public, anon, authenticated;
grant usage on schema ej_vip_private to anon, authenticated;

-- Pilot is private by default; capture only the administrators active at installation.
create table ej_vip_private.settings(
  singleton boolean primary key default true check(singleton),
  public_enrollment boolean not null default false
);
insert into ej_vip_private.settings(singleton,public_enrollment) values(true,false);
create table ej_vip_private.pilot_staff(user_id uuid primary key);
insert into ej_vip_private.pilot_staff(user_id)
  select id from public.profiles where activo and rol='Administradora';
alter table ej_vip_private.settings enable row level security;
alter table ej_vip_private.pilot_staff enable row level security;

create table ej_vip_private.requests(
  phone text primary key check(phone ~ '^6[0-9]{7}$'),
  name text not null check(char_length(name) between 2 and 100),
  requested_at timestamptz not null default now()
);
create table ej_vip_private.members(
  id uuid primary key default gen_random_uuid(),
  phone text not null unique check(phone ~ '^6[0-9]{7}$'),
  name text not null check(char_length(name) between 2 and 100),
  token text not null unique default (replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','')),
  created_at timestamptz not null default now(),
  created_by uuid not null,
  pilot_owner uuid unique references ej_vip_private.pilot_staff(user_id),
  active boolean not null default true
);
-- Keep order ID as an immutable reference; never prevent deletion/edit of an existing order.
create table ej_vip_private.stamps(
  order_id uuid primary key,
  member_id uuid not null references ej_vip_private.members(id),
  order_number text not null,
  amount numeric not null check(amount >= 5),
  created_at timestamptz not null default now(),
  created_by uuid not null
);
create index on ej_vip_private.stamps(member_id);
create table ej_vip_private.certificates(
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references ej_vip_private.members(id),
  code text not null unique default ('EJ-' || upper(replace(gen_random_uuid()::text,'-',''))),
  value numeric not null default 10 check(value=10),
  issued_at timestamptz not null default now(),
  issued_by uuid not null,
  redeemed_at timestamptz,
  redeemed_by uuid,
  redemption_order uuid unique,
  redemption_order_number text,
  check((redeemed_at is null and redeemed_by is null and redemption_order is null) or
        (redeemed_at is not null and redeemed_by is not null and redemption_order is not null))
);
create index on ej_vip_private.certificates(member_id);
alter table ej_vip_private.requests enable row level security;
alter table ej_vip_private.members enable row level security;
alter table ej_vip_private.stamps enable row level security;
alter table ej_vip_private.certificates enable row level security;
revoke all on all tables in schema ej_vip_private from public, anon, authenticated;

create function ej_vip_private.phone(raw text) returns text
language sql immutable set search_path='' as $$
  select case when d ~ '^5076[0-9]{7}$' then right(d,8) when d ~ '^6[0-9]{7}$' then d else null end
  from (select regexp_replace(coalesce(raw,''),'[^0-9]','','g') d) q
$$;
-- Order contact takes precedence, followed by its client record if missing.
create function ej_vip_private.eligible(mid uuid)
returns table(order_id uuid, order_number text, order_date date, amount numeric)
language sql stable set search_path='' as $$
  select p.id,p.numero,p.fecha,p.total
  from public.pedidos p
  left join public.clientes c on c.id=p.cliente_id
  join ej_vip_private.members m on m.id=mid
  where m.active and p.estado <> 'Cancelado' and p.total >= 5
    and p.fecha >= (m.created_at at time zone 'America/Panama')::date
    and coalesce(ej_vip_private.phone(p.telefono), ej_vip_private.phone(c.telefono))=m.phone
    and coalesce((select sum(co.monto) from public.cobros co where co.pedido_id=p.id),0)>=p.total
$$;
create function ej_vip_private.valid_stamps(mid uuid) returns integer
language sql stable set search_path='' as $$
  select count(*)::integer from ej_vip_private.stamps s
    join ej_vip_private.eligible(mid) e on e.order_id=s.order_id where s.member_id=mid
$$;
create function ej_vip_private.summary(mid uuid) returns jsonb
language sql stable set search_path='' as $$
  with counts as (
    select ej_vip_private.valid_stamps(mid) as earned,
      (select count(*)::integer from ej_vip_private.certificates c where c.member_id=mid) as issued,
      (select count(*)::integer from ej_vip_private.certificates c where c.member_id=mid and c.redeemed_at is null) as pending
  )
  select jsonb_build_object('valid_stamps',earned,'stamps',greatest(0,earned-issued*10),
    'available_certificates',greatest(0,earned/10-issued),
    'issued',issued,'pending',pending,'hold',earned<issued*10) from counts
$$;
-- Anonymous callers may only read this single enrollment flag, not settings or identities.
create function ej_vip_private.enrollment_open() returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce((select public_enrollment from ej_vip_private.settings where singleton),false)
$$;

-- Public writes are limited to an unverified enrollment request. Repeated phone submissions do not overwrite.
create function ej_vip_private.request(p_name text,p_phone text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare ph text:=ej_vip_private.phone(p_phone); nm text:=trim(coalesce(p_name,''));
begin
  if not ej_vip_private.enrollment_open() then return jsonb_build_object('received',false,'closed',true); end if;
  if ph is null or char_length(nm) not between 2 and 100 then raise exception 'Indica un nombre válido y un celular de Panamá.'; end if;
  -- Serialize new anonymous submissions, bound the unverified queue, and never overwrite an existing request.
  -- If the queue is full the client can contact EJ by WhatsApp. No paid CAPTCHA is required for this safeguard.
  perform pg_advisory_xact_lock(917425,1);
  if exists(select 1 from ej_vip_private.members where phone=ph) or exists(select 1 from ej_vip_private.requests where phone=ph) then
    return jsonb_build_object('received',true);
  end if;
  if (select count(*) from ej_vip_private.requests) >= 100 or
     (select count(*) from ej_vip_private.requests where requested_at >= now()-interval '1 hour') >= 30 then
    return jsonb_build_object('received',false);
  end if;
  insert into ej_vip_private.requests(phone,name) values(ph,nm) on conflict(phone) do nothing;
  return jsonb_build_object('received',true);
end $$;
-- Token-only read: never expose phone, requests, orders, personal contact list, or the customer's secret.
create function ej_vip_private.card(p_token text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare m ej_vip_private.members%rowtype;
begin
  if p_token is null or p_token !~ '^[0-9a-f]{64}$' then return null; end if;
  select * into m from ej_vip_private.members where token=p_token and active;
  if not found then return null; end if;
  return jsonb_build_object('name',m.name,'member_since',m.created_at,'member_number',upper(left(m.id::text,8)))
    || ej_vip_private.summary(m.id);
end $$;

-- Staff-only operations. A row lock serializes changes for each membership.
create function ej_vip_private.staff(p_action text,p_phone text,p_name text,p_order uuid,p_certificate uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare ph text:=ej_vip_private.phone(p_phone); m ej_vip_private.members%rowtype;
  nm text:=trim(coalesce(p_name,'')); eligible_order record; cert ej_vip_private.certificates%rowtype;
  summary_data jsonb; out_data jsonb; order_number text;
  pilot boolean:=not ej_vip_private.enrollment_open(); pilot_name text; existing_phone text;
begin
  if auth.uid() is null or not public.is_active_admin() then raise exception 'Acceso restringido a administradoras activas.' using errcode='42501'; end if;
  if pilot and not exists(select 1 from ej_vip_private.pilot_staff where user_id=auth.uid()) then
    raise exception 'Piloto privado: acceso limitado al personal autorizado.' using errcode='42501';
  end if;
  if pilot then
    select nombre into pilot_name from public.profiles where id=auth.uid();
    select phone into existing_phone from ej_vip_private.members where pilot_owner=auth.uid();
  end if;
  if p_action='status' then
    return jsonb_build_object('pilot',pilot,'pilot_name',pilot_name,'pilot_phone',existing_phone);
  end if;
  if p_action='requests' then
    return coalesce((select jsonb_agg(to_jsonb(r) order by r.requested_at desc) from (select * from ej_vip_private.requests order by requested_at desc limit 100) r),'[]'::jsonb);
  end if;
  if ph is null then raise exception 'Escribe un celular de Panamá válido.'; end if;
  select * into m from ej_vip_private.members where phone=ph for update;
  if p_action='register' then
    if m.id is not null then raise exception 'El número ya tiene una membresía. Busca su tarjeta.'; end if;
    if pilot then
      if existing_phone is not null then raise exception 'Ya tienes una tarjeta de piloto. Busca tu propio celular registrado.'; end if;
      if trim(coalesce(pilot_name,''))='' then raise exception 'No se pudo confirmar el nombre de tu perfil.'; end if;
      insert into ej_vip_private.members(phone,name,created_by,pilot_owner) values(ph,pilot_name,auth.uid(),auth.uid()) returning * into m;
    else
      if char_length(nm) not between 2 and 100 then raise exception 'Escribe el nombre confirmado de la clienta.'; end if;
      insert into ej_vip_private.members(phone,name,created_by) values(ph,nm,auth.uid()) returning * into m;
    end if;
    delete from ej_vip_private.requests where phone=ph;
  elsif p_action='dismiss' then
    delete from ej_vip_private.requests where phone=ph;
    return jsonb_build_object('dismissed',true);
  elsif p_action='lookup' and m.id is null then
    return jsonb_build_object('member',null,'request',(select to_jsonb(r) from ej_vip_private.requests r where phone=ph),'pilot',pilot,'pilot_name',pilot_name,'pilot_phone',existing_phone);
  elsif m.id is null or not m.active then
    raise exception 'La membresía no está activa.';
  elsif p_action='stamp' then
    select * into eligible_order from ej_vip_private.eligible(m.id) where order_id=p_order;
    if not found then raise exception 'El pedido no es elegible: verifica número, pago completo, fecha y valor mínimo B/.5.'; end if;
    insert into ej_vip_private.stamps(order_id,member_id,order_number,amount,created_by)
      values(eligible_order.order_id,m.id,eligible_order.order_number,eligible_order.amount,auth.uid()) on conflict(order_id) do nothing;
    if not found then raise exception 'Este pedido ya tiene un sello. No puede duplicarse.'; end if;
  elsif p_action='issue' then
    summary_data:=ej_vip_private.summary(m.id);
    if (summary_data->>'available_certificates')::integer<1 then raise exception 'Se necesitan 10 sellos válidos sin utilizar.'; end if;
    insert into ej_vip_private.certificates(member_id,issued_by) values(m.id,auth.uid());
  elsif p_action='redeem' then
    select * into cert from ej_vip_private.certificates where id=p_certificate and member_id=m.id for update;
    if not found or cert.redeemed_at is not null then raise exception 'Certificado no disponible.'; end if;
    summary_data:=ej_vip_private.summary(m.id);
    if (summary_data->>'hold')::boolean then raise exception 'Hay sellos anulados o pendientes. Revisa antes de canjear.'; end if;
    select p.numero into order_number from public.pedidos p left join public.clientes c on c.id=p.cliente_id
      where p.id=p_order and p.estado<>'Cancelado'
      and p.fecha >= (cert.issued_at at time zone 'America/Panama')::date
      and p.created_at >= cert.issued_at
      and coalesce(ej_vip_private.phone(p.telefono),ej_vip_private.phone(c.telefono))=m.phone;
    if not found then raise exception 'El canje debe asociarse a un pedido nuevo de la misma clienta.'; end if;
    if exists(select 1 from ej_vip_private.stamps s where s.order_id=p_order and s.created_at<=cert.issued_at) then raise exception 'El canje debe ser en otra compra.'; end if;
    update ej_vip_private.certificates set redeemed_at=now(),redeemed_by=auth.uid(),redemption_order=p_order,redemption_order_number=order_number where id=cert.id;
  elsif p_action='rotate' then
    update ej_vip_private.members set token=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','') where id=m.id returning * into m;
  elsif p_action not in ('lookup','register') then raise exception 'Operación no válida.';
  end if;
  out_data:=jsonb_build_object('pilot',pilot,'member',jsonb_build_object('name',m.name,'phone',m.phone,'token',m.token,'id',m.id,'active',m.active),
    'balance',ej_vip_private.summary(m.id),
    'orders',coalesce((select jsonb_agg(to_jsonb(e) order by e.order_date desc) from ej_vip_private.eligible(m.id) e where not exists(select 1 from ej_vip_private.stamps s where s.order_id=e.order_id)),'[]'::jsonb),
    'history',coalesce((select jsonb_agg(jsonb_build_object('number',s.order_number,'amount',s.amount,'created_at',s.created_at,'valid',e.order_id is not null) order by s.created_at desc)
      from ej_vip_private.stamps s left join ej_vip_private.eligible(m.id) e on e.order_id=s.order_id where s.member_id=m.id),'[]'::jsonb),
    'certificates',coalesce((select jsonb_agg(to_jsonb(c) - 'issued_by' - 'redeemed_by' order by c.issued_at desc) from ej_vip_private.certificates c where c.member_id=m.id),'[]'::jsonb),
    'redemption_orders',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'number',p.numero,'amount',p.total,'created_at',p.created_at,'stamp_created_at',(select st.created_at from ej_vip_private.stamps st where st.order_id=p.id)) order by p.fecha desc)
      from public.pedidos p left join public.clientes c on c.id=p.cliente_id
      where p.estado<>'Cancelado' and p.fecha >= (m.created_at at time zone 'America/Panama')::date and coalesce(ej_vip_private.phone(p.telefono),ej_vip_private.phone(c.telefono))=m.phone
      and not exists(select 1 from ej_vip_private.certificates ce where ce.redemption_order=p.id)),'[]'::jsonb));
  return out_data;
end $$;
revoke execute on all functions in schema ej_vip_private from public, anon, authenticated;
grant execute on function ej_vip_private.request(text,text),ej_vip_private.card(text),ej_vip_private.enrollment_open() to anon,authenticated;
grant execute on function ej_vip_private.staff(text,text,text,uuid,uuid) to authenticated;

-- Exposed RPCs are security INVOKER; privileged code lives in the non-exposed private schema.
create function public.ej_vip_enrollment_open() returns boolean
language sql stable security invoker set search_path='' as $$ select ej_vip_private.enrollment_open() $$;
create function public.ej_vip_request(p_name text,p_phone text) returns jsonb
language sql security invoker set search_path='' as $$ select ej_vip_private.request(p_name,p_phone) $$;
create function public.ej_vip_card(p_token text) returns jsonb
language sql stable security invoker set search_path='' as $$ select ej_vip_private.card(p_token) $$;
create function public.ej_vip_staff(p_action text,p_phone text default null,p_name text default null,p_order uuid default null,p_certificate uuid default null) returns jsonb
language sql security invoker set search_path='' as $$ select ej_vip_private.staff(p_action,p_phone,p_name,p_order,p_certificate) $$;
revoke all on function public.ej_vip_enrollment_open(),public.ej_vip_request(text,text),public.ej_vip_card(text),public.ej_vip_staff(text,text,text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.ej_vip_enrollment_open(),public.ej_vip_request(text,text),public.ej_vip_card(text) to anon,authenticated;
grant execute on function public.ej_vip_staff(text,text,text,uuid,uuid) to authenticated;
commit;
