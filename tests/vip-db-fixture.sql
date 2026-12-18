-- Isolated PostgreSQL fixture. NOT a production migration.
-- Only a blank test database may be used.
DO $$ BEGIN
 IF to_regclass('public.pedidos') IS NOT NULL OR to_regnamespace('ej_vip_private') IS NOT NULL THEN
   RAISE EXCEPTION 'This fixture must run in an empty, disposable database.';
 END IF;
END $$;
create role anon nologin;
create role authenticated nologin;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to anon,authenticated;
grant execute on function auth.uid() to anon,authenticated;
create table public.profiles(
 id uuid primary key, nombre text not null, rol text not null default 'Administradora', activo boolean not null default true, created_at timestamptz not null default now()
);
create table public.clientes(
 id uuid primary key default gen_random_uuid(), nombre text not null, telefono text, activo boolean not null default true, created_at timestamptz not null default now()
);
create table public.pedidos(
 id uuid primary key default gen_random_uuid(), numero text not null unique, fecha date not null default current_date,
 cliente_id uuid references public.clientes(id), telefono text, estado text not null default 'Pendiente',
 descuento numeric not null default 0, subtotal numeric not null default 0, total numeric not null default 0, created_at timestamptz not null default now()
);
create table public.cobros(
 id uuid primary key default gen_random_uuid(), pedido_id uuid not null references public.pedidos(id),
 fecha date not null default current_date, monto numeric not null, created_at timestamptz not null default now()
);
create function public.is_active_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and activo and rol='Administradora')
$$;
alter table public.profiles enable row level security;
alter table public.clientes enable row level security;
alter table public.pedidos enable row level security;
alter table public.cobros enable row level security;
create policy admin_profiles on public.profiles for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());
create policy admin_clientes on public.clientes for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());
create policy admin_pedidos on public.pedidos for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());
create policy admin_cobros on public.cobros for all to authenticated using (public.is_active_admin()) with check (public.is_active_admin());
grant select,insert,update,delete on public.profiles,public.clientes,public.pedidos,public.cobros to authenticated;
insert into public.profiles(id,nombre,rol,activo) values
 ('00000000-0000-4000-8000-000000000001','ADMIN FICTICIA','Administradora',true),
 ('00000000-0000-4000-8000-000000000002','NO ADMIN FICTICIA','Empleada',true),
 ('00000000-0000-4000-8000-000000000003','INACTIVA FICTICIA','Administradora',false);
insert into public.clientes(id,nombre,telefono) values
 ('00000000-0000-4000-8000-000000000100','CLIENTA FICTICIA','+507 6000-0001'),
 ('00000000-0000-4000-8000-000000000101','OTRA CLIENTA FICTICIA','6000-0002');
