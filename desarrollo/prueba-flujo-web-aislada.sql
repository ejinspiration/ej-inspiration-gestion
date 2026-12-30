-- EJ Inspiration · ensayo aislado. Solo tablas temporales y datos ficticios.
create temporary table ej_t_stock(sku text primary key, qty int not null check(qty>=0), price numeric(12,2) not null) on commit drop;
create temporary table ej_t_orders(id text primary key, customer text not null, subtotal numeric(12,2) not null, delivery numeric(12,2) not null, total numeric(12,2) not null, status text not null default 'pendiente', mode text not null) on commit drop;
create temporary table ej_t_lines(order_id text references ej_t_orders, sku text references ej_t_stock, qty int not null check(qty>0), price numeric(12,2) not null, primary key(order_id,sku)) on commit drop;
create temporary table ej_t_payments(event_id text primary key, order_id text unique references ej_t_orders, amount numeric(12,2) not null) on commit drop;
create temporary table ej_t_notices(order_id text references ej_t_orders, kind text not null, primary key(order_id,kind)) on commit drop;
create temporary table ej_t_stamps(order_id text primary key references ej_t_orders, customer text not null) on commit drop;
create temporary table ej_t_bonuses(customer text not null, cycle int not null, amount numeric(12,2) not null default 10, primary key(customer,cycle)) on commit drop;
create temporary table ej_t_tests(test text primary key, result text not null) on commit drop;
insert into ej_t_stock values ('BOX-TEST',10,3),('AGENDA-TEST',6,12),('PEN-TEST',1,8);
create function pg_temp.ej_t_checkout(p_id text,p_customer text,p_mode text,p_zone text,p_lines jsonb) returns numeric language plpgsql as $$
declare e record; s numeric:=0; d numeric; existing numeric; n int;
begin
 if p_mode not in ('retiro','delivery','nacional') then raise exception 'modo inválido'; end if;
 d:=case when p_mode<>'delivery' then 0 when p_zone='Urracá' then 8 when p_zone='Santiago (cabecera)' then 2.50 else null end;
 if d is null then raise exception 'zona inválida'; end if;
 if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'carrito vacío'; end if;
 -- misma solicitud: no descuenta ni genera aviso dos veces.
 select total into existing from ej_t_orders where id=p_id;
 if found then return existing; end if;
 insert into ej_t_orders(id,customer,subtotal,delivery,total,mode) values(p_id,p_customer,0,d,0,p_mode);
 for e in select sku,sum(qty)::int as qty from jsonb_to_recordset(p_lines) as x(sku text,qty int) group by sku order by sku loop
  if e.qty is null or e.qty<=0 then raise exception 'cantidad inválida'; end if;
  update ej_t_stock set qty=qty-e.qty where sku=e.sku and qty>=e.qty;
  get diagnostics n=row_count;
  if n<>1 then raise exception 'stock insuficiente'; end if;
  insert into ej_t_lines select p_id,sku,e.qty,price from ej_t_stock where sku=e.sku;
  select s+price*e.qty into s from ej_t_stock where sku=e.sku;
 end loop;
 update ej_t_orders set subtotal=s,total=s+d where id=p_id;
 insert into ej_t_notices values(p_id,'pedido_nuevo');
 return s+d;
end $$;
create function pg_temp.ej_t_payment(p_event text,p_order text,p_amount numeric,p_verified boolean) returns text language plpgsql as $$
declare o ej_t_orders%rowtype; stamps int;
begin
 if not p_verified then raise exception 'evento no verificado'; end if;
 select * into strict o from ej_t_orders where id=p_order for update;
 if p_amount<>o.total then raise exception 'monto no coincide'; end if;
 if o.status='pagado' then
   if exists(select 1 from ej_t_payments where event_id=p_event and order_id=p_order and amount=p_amount) then return 'duplicado'; end if;
   raise exception 'pedido ya pagado: conciliar';
 end if;
 insert into ej_t_payments values(p_event,p_order,p_amount);
 update ej_t_orders set status='pagado' where id=p_order;
 insert into ej_t_notices values(p_order,'pago_confirmado');
 if o.subtotal>=10 then
  insert into ej_t_stamps values(p_order,o.customer);
  select count(*) into stamps from ej_t_stamps where customer=o.customer;
  if stamps%6=0 then insert into ej_t_bonuses(customer,cycle) values(o.customer,stamps/6); end if;
 end if;
 return 'pagado';
end $$;
do $$
declare i int; total numeric; ok boolean;
begin
 total:=pg_temp.ej_t_checkout('T1','CLIENTE-TEST','delivery','Urracá','[{"sku":"AGENDA-TEST","qty":1},{"sku":"BOX-TEST","qty":1}]');
 if total<>23 then raise exception 'total incorrecto'; end if;
 insert into ej_t_tests values('Urracá: B/.8 y precio calculado en servidor','OK');
 perform pg_temp.ej_t_checkout('T1','CLIENTE-TEST','delivery','Urracá','[{"sku":"AGENDA-TEST","qty":1}]');
 if (select qty from ej_t_stock where sku='AGENDA-TEST')<>5 then raise exception 'descuento doble'; end if;
 insert into ej_t_tests values('Reintento de checkout no duplica movimiento','OK');
 ok:=false;begin perform pg_temp.ej_t_checkout('FAIL','CLIENTE-TEST','retiro','','[{"sku":"BOX-TEST","qty":1},{"sku":"PEN-TEST","qty":2}]');exception when others then if sqlerrm='stock insuficiente' then ok:=true;else raise;end if;end;
 if not ok or exists(select 1 from ej_t_orders where id='FAIL') or (select qty from ej_t_stock where sku='BOX-TEST')<>9 then raise exception 'rollback incorrecto';end if;
 insert into ej_t_tests values('Stock insuficiente: rollback sin pedido parcial','OK');
 ok:=false;begin perform pg_temp.ej_t_payment('EVT-FAKE','T1',23,false);exception when others then if sqlerrm='evento no verificado' then ok:=true;else raise;end if;end;
 if not ok then raise exception 'evento falso aceptado';end if;
 insert into ej_t_tests values('Pago no verificado rechazado','OK');
 ok:=false;begin perform pg_temp.ej_t_payment('EVT-WRONG','T1',22,true);exception when others then if sqlerrm='monto no coincide' then ok:=true;else raise;end if;end;
 if not ok then raise exception 'monto erróneo aceptado';end if;
 insert into ej_t_tests values('Pago por importe diferente rechazado','OK');
 perform pg_temp.ej_t_payment('EVT1','T1',23,true);
 if pg_temp.ej_t_payment('EVT1','T1',23,true)<>'duplicado' or (select count(*) from ej_t_payments)<>1 or (select count(*) from ej_t_stamps)<>1 then raise exception 'pago duplicado';end if;
 insert into ej_t_tests values('Pago repetido no duplica cobro ni sello','OK');
 for i in 2..6 loop
  total:=pg_temp.ej_t_checkout('T'||i,'CLIENTE-TEST','nacional','','[{"sku":"AGENDA-TEST","qty":1}]');
  if total<>12 then raise exception 'flete nacional incluido';end if;
  perform pg_temp.ej_t_payment('EVT'||i,'T'||i,total,true);
 end loop;
 if (select count(*) from ej_t_stamps)<>6 or (select count(*) from ej_t_bonuses)<>1 or (select amount from ej_t_bonuses)<>10 then raise exception 'bono incorrecto';end if;
 insert into ej_t_tests values('Seis pedidos pagados elegibles: bono de B/.10','OK');
 insert into ej_t_tests values('Nacional: flete excluido del cobro','OK');
 total:=pg_temp.ej_t_checkout('LOW','CLIENTE-TEST','delivery','Urracá','[{"sku":"BOX-TEST","qty":1}]');
 perform pg_temp.ej_t_payment('EVTLOW','LOW',total,true);
 if (select count(*) from ej_t_stamps)<>6 then raise exception 'sello por delivery';end if;
 insert into ej_t_tests values('Delivery no cuenta para mínimo B/.10 en productos','OK');
 if (select count(*) from ej_t_notices)<>14 then raise exception 'avisos incorrectos';end if;
 insert into ej_t_tests values('Aviso de pedido nuevo y pago por pedido, sin duplicados','OK');
end $$;
select * from ej_t_tests order by test;