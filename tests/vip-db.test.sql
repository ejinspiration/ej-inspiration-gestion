-- Tests: run ONLY in the disposable PostgreSQL database created by vip-db-fixture.sql.
\set ON_ERROR_STOP on
set timezone='America/Panama';
-- Pilot mode must fail closed, without any public writes. Only the pre-existing administrator is allowed one pilot card.
set role anon;
do $$ begin
 if public.ej_vip_enrollment_open() is distinct from false then raise exception 'Public enrollment unexpectedly open'; end if;
 if (public.ej_vip_request('Unsolicited','60000008')->>'received')::boolean is distinct from false then raise exception 'Pilot accepted public enrollment'; end if;
end $$;
reset role;
insert into public.profiles(id,nombre,rol,activo) values('00000000-0000-4000-8000-000000000004','NEW ADMIN FICTICIA','Administradora',true);
set role authenticated;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000004';
do $$ begin
 begin perform public.ej_vip_staff('status'); raise exception 'New administrator bypassed explicit pilot scope';
 exception when insufficient_privilege then null; end;
end $$;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
do $$ declare result jsonb; begin
 result:=public.ej_vip_staff('status');
 if (result->>'pilot')::boolean is distinct from true or result->>'pilot_name' is distinct from 'ADMIN FICTICIA' then raise exception 'Pilot status incorrect'; end if;
 result:=public.ej_vip_staff('register','60000009','Nombre arbitrario');
 if result->'member'->>'name' is distinct from 'ADMIN FICTICIA' then raise exception 'Pilot allowed registration under another name'; end if;
 begin perform public.ej_vip_staff('register','60000008','Segunda'); raise exception 'Second pilot card accepted';
 exception when others then if sqlerrm not like 'Ya tienes una tarjeta%' then raise; end if; end;
 if public.ej_vip_staff('status')->>'pilot_phone' is distinct from '60000009' then raise exception 'Pilot card recovery failed'; end if;
end $$;
reset role;
do $$ begin
 if (select count(*) from ej_vip_private.requests)<>0 then raise exception 'Closed enrollment inserted a request'; end if;
end $$;
-- ONLY this isolated fixture now simulates the later public launch.
update ej_vip_private.settings set public_enrollment=true where singleton;

-- Guest cannot see tables or grant stamps; may request a new membership.
set role anon;
do $$
begin
  if public.ej_vip_card(repeat('a',64)) is not null then raise exception 'Unknown token disclosed information'; end if;
  begin perform public.ej_vip_staff('requests'); raise exception 'Guest could execute staff RPC';
  exception when insufficient_privilege then null; end;
  begin perform * from ej_vip_private.members; raise exception 'Guest could read members';
  exception when insufficient_privilege then null; end;
  if not (public.ej_vip_request('Ana Prueba','+507 6000-0001')->>'received')::boolean then raise exception 'Registration failed'; end if;
  perform public.ej_vip_request('Nombre no autorizado','60000001');
  begin perform public.ej_vip_request('Incorrecta','123'); raise exception 'Invalid phone accepted';
  exception when others then if sqlerrm not like 'Indica un nombre%' then raise; end if; end;
end $$;
reset role;
-- A valid login without the active administrator role is denied.
set role authenticated;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000002';
do $$ begin
  begin perform public.ej_vip_staff('requests'); raise exception 'Non-admin could execute staff RPC';
  exception when insufficient_privilege then null; end;
end $$;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000003';
do $$ begin
  begin perform public.ej_vip_staff('requests'); raise exception 'Inactive admin could execute staff RPC';
  exception when insufficient_privilege then null; end;
end $$;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
do $$ declare result jsonb; begin
 result:=public.ej_vip_staff('lookup','6000-0001');
 if result->'request'->>'name' <> 'Ana Prueba' then raise exception 'Repeated request overwrote identity'; end if;
 result:=public.ej_vip_staff('register','+507 6000-0001','Ana Verificada');
 if result->'member'->>'name' <> 'Ana Verificada' or (result->'balance'->>'stamps')::int <> 0 then raise exception 'Activation failed'; end if;
 if jsonb_array_length(public.ej_vip_staff('requests')) <> 0 then raise exception 'Activated request still pending'; end if;
 begin perform public.ej_vip_staff('register','60000001','Duplicate'); raise exception 'Duplicate member accepted';
 exception when others then if sqlerrm not like 'El número ya tiene%' then raise; end if; end;
 begin perform * from ej_vip_private.members; raise exception 'Admin bypassed direct table restriction';
 exception when insufficient_privilege then null; end;
 perform set_config('ej.test.token',result->'member'->>'token',false);
end $$;
reset role;
set role anon;
do $$ declare card jsonb; begin
 card:=public.ej_vip_card(current_setting('ej.test.token'));
 if card->>'name' <> 'Ana Verificada' or (card->>'stamps')::int <> 0 then raise exception 'Card activation not reflected'; end if;
 if card ?| array['phone','token','id','orders','history','certificates'] then raise exception 'Card disclosed internal data'; end if;
end $$;
reset role;
-- Inputs controlled entirely by the disposable database.
insert into public.pedidos(id,numero,fecha,cliente_id,telefono,estado,subtotal,total)
select ('00000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid,'PRUEBA-'||i,
 current_date-(case when i=214 then 1 else 0 end),
 case when i=215 then '00000000-0000-4000-8000-000000000101'::uuid else '00000000-0000-4000-8000-000000000100'::uuid end,
 case when i=201 then '+507 6000-0001' when i=215 then '60000002' else null end,
 case when i=213 then 'Cancelado' else 'Entregado' end,
 case when i=211 then 4.99 else 5 end,case when i=211 then 4.99 else 5 end
from generate_series(201,216) i;
insert into public.cobros(pedido_id,monto)
 select id,case when numero='PRUEBA-201' then 2 else total end from public.pedidos where numero<>'PRUEBA-212';
set role authenticated;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
do $$ declare i int; result jsonb; begin
 if jsonb_array_length(public.ej_vip_staff('lookup','60000001')->'orders') <> 10 then raise exception 'Wrong eligibility count'; end if;
 -- 201 is not yet fully paid. 211-215 are ineligible for distinct reasons.
 foreach i in array array[201,211,212,213,214,215] loop
   begin
     perform public.ej_vip_staff('stamp','60000001',p_order=>('00000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid);
     raise exception 'Ineligible order accepted: %',i;
   exception when others then if sqlerrm not like 'El pedido no es elegible%' then raise; end if; end;
 end loop;
end $$;
reset role;
insert into public.cobros(pedido_id,monto) values('00000000-0000-4000-8000-000000000201',3);
set role authenticated;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
do $$ declare i int; result jsonb; begin
 for i in 201..210 loop
  result:=public.ej_vip_staff('stamp','60000001',p_order=>('00000000-0000-4000-8000-'||lpad(i::text,12,'0'))::uuid);
  if (result->'balance'->>'stamps')::int <> i-200 then raise exception 'Incorrect balance after stamp %',i; end if;
 end loop;
 begin perform public.ej_vip_staff('stamp','60000001',p_order=>'00000000-0000-4000-8000-000000000201'); raise exception 'Duplicate stamp accepted';
 exception when others then if sqlerrm not like 'Este pedido ya tiene%' then raise; end if; end;
 if (result->'balance'->>'available_certificates')::int <> 1 then raise exception 'Ten stamps did not unlock reward'; end if;
 result:=public.ej_vip_staff('issue','60000001');
 if (result->'balance'->>'stamps')::int <> 0 or (result->'balance'->>'pending')::int <> 1 or (result->'certificates'->0->>'value')::numeric<>10 then raise exception 'Certificate value/consumption incorrect'; end if;
 perform set_config('ej.test.certificate',result->'certificates'->0->>'id',false);
 begin perform public.ej_vip_staff('issue','60000001'); raise exception 'Duplicate reward allowed';
 exception when others then if sqlerrm not like 'Se necesitan 10%' then raise; end if; end;
 begin perform public.ej_vip_staff('redeem','60000001',p_order=>'00000000-0000-4000-8000-000000000216',p_certificate=>current_setting('ej.test.certificate')::uuid); raise exception 'Old purchase used for reward';
 exception when others then if sqlerrm not like 'El canje debe asociarse%' then raise; end if; end;
end $$;
reset role;
-- Reward is suspended when a contributing purchase is canceled.
update public.pedidos set estado='Cancelado' where numero='PRUEBA-201';
insert into public.pedidos(id,numero,fecha,cliente_id,estado,subtotal,total) values('00000000-0000-4000-8000-000000000218','PRUEBA-NUEVA',current_date,'00000000-0000-4000-8000-000000000100','Pendiente',20,10);
set role authenticated;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
do $$ declare result jsonb; begin
 result:=public.ej_vip_staff('lookup','60000001');
 if not (result->'balance'->>'hold')::boolean or (result->'balance'->>'valid_stamps')::int<>9 then raise exception 'Cancelled order still counted'; end if;
 begin perform public.ej_vip_staff('redeem','60000001',p_order=>'00000000-0000-4000-8000-000000000218',p_certificate=>current_setting('ej.test.certificate')::uuid); raise exception 'Suspended reward redeemed';
 exception when others then if sqlerrm not like 'Hay sellos anulados%' then raise; end if; end;
end $$;
reset role;
update public.pedidos set estado='Entregado' where numero='PRUEBA-201';
set role authenticated;
set request.jwt.claim.sub='00000000-0000-4000-8000-000000000001';
do $$ declare result jsonb; begin
 result:=public.ej_vip_staff('redeem','60000001',p_order=>'00000000-0000-4000-8000-000000000218',p_certificate=>current_setting('ej.test.certificate')::uuid);
 if (result->'balance'->>'pending')::int<>0 or result->'certificates'->0->>'redemption_order_number'<>'PRUEBA-NUEVA' then raise exception 'Redemption not recorded'; end if;
 begin perform public.ej_vip_staff('redeem','60000001',p_order=>'00000000-0000-4000-8000-000000000218',p_certificate=>current_setting('ej.test.certificate')::uuid); raise exception 'Duplicate redemption';
 exception when others then if sqlerrm not like 'Certificado no disponible%' then raise; end if; end;
 result:=public.ej_vip_staff('rotate','60000001');
 if result->'member'->>'token'=current_setting('ej.test.token') then raise exception 'Token did not rotate'; end if;
 perform set_config('ej.test.new_token',result->'member'->>'token',false);
end $$;
reset role;
set role anon;
do $$ begin
 if public.ej_vip_card(current_setting('ej.test.token')) is not null then raise exception 'Revoked token can still read card'; end if;
 if public.ej_vip_card(current_setting('ej.test.new_token'))->>'name'<>'Ana Verificada' then raise exception 'Replacement token not valid'; end if;
end $$;
reset role;
-- VIP does not edit real order balance or payment records, even on redemption.
do $$ begin
 if (select total from public.pedidos where numero='PRUEBA-NUEVA')<>10 then raise exception 'VIP changed order accounting'; end if;
 if (select count(*) from ej_vip_private.stamps)<>10 then raise exception 'Unexpected stamp count'; end if;
 if (select count(*) from ej_vip_private.certificates)<>1 then raise exception 'Unexpected certificate count'; end if;
end $$;
-- Anonymous requests are bounded to 30 pending new requests per hour; repeat stays idempotent.
set role anon;
do $$ declare i int; r jsonb; begin
 for i in 1..30 loop
  r:=public.ej_vip_request('Solicitud ficticia '||i,'6999'||lpad(i::text,4,'0'));
  if (r->>'received')::boolean is distinct from true then raise exception 'Unexpected queue rejection at %',i; end if;
 end loop;
 r:=public.ej_vip_request('Solicitud adicional','69990031');
 if (r->>'received')::boolean is distinct from false then raise exception 'Registration queue limit not enforced'; end if;
 r:=public.ej_vip_request('Solicitud repetida','69990001');
 if (r->>'received')::boolean is distinct from true then raise exception 'Repeated request improperly denied'; end if;
end $$;
reset role;
select 'PASS: closed pilot, one card per authorized administrator, bounded registration queue, role security, registration, private token, B/.5 minimum, partial payments, canceled and old purchases, one stamp, 10-stamp reward, single redemption, cancellation hold, token rotation and no accounting changes' as result;
