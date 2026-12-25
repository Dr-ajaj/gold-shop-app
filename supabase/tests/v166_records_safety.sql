-- Scenario test for v166_records_safety (run with supabase/tests/run.sh).
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role','authenticated', 'email', case when p_sub::text like '%d1' then 'dev@example.com' when p_sub::text like '%c1' then 'sales@x.com' else 'owner@x.com' end)::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin perform set_config('role', 'postgres', false); perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.expect_err(p_sql text, p_state text) returns text language plpgsql as $$
begin
  execute p_sql;
  raise exception 'EXPECTED ERROR % but succeeded: %', p_state, p_sql;
exception when others then
  if sqlstate <> p_state then raise exception 'EXPECTED % got % (%) for %', p_state, sqlstate, sqlerrm, p_sql; end if;
  return 'ok ' || p_state || ' ' || sqlerrm;
end $$;
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;
create or replace function pg_temp.sale(p_id text, p_weight numeric, p_received numeric, p_paid numeric, p_base text, p_more jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('row', jsonb_build_object('id', p_id, 'date', '2026-12-25', 'karat', 21, 'price', 100, 'weight', p_weight,
      'received_usd', p_received, 'fee', 0, 'note', '', 'debt_usd', 0, 'returned_at', null, 'exchange_id', null) || p_more,
    'payments', jsonb_build_array(jsonb_build_object('method','cash','currency','USD','amount',p_paid,'rate',null,'is_change',false)))
    || case when p_base is null then '{}'::jsonb else jsonb_build_object('base', p_base) end;
$$;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active)
  values (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;

-- ---------- atomic save, sent twice, stale edit
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000001', 5, 500, 500, 'new'))) as r \gset
select pg_temp.check((select count(*) = 1 from public.sale_payments where sale_id = '11111111-0000-0000-0000-000000000001'), 'sale and payment saved');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000001', 5, 500, 500, 'new')));
select pg_temp.check((select count(*) = 1 and bool_and(updated_at is null) from public.sales), 'sent twice changes nothing');
-- device A returns the piece; device B still holds the first copy
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000001', 5, 500, 500, '', '{"returned_at":"2026-12-25T10:00:00Z"}'))) ->> '11111111-0000-0000-0000-000000000001' as v1 \gset
select pg_temp.check(:'v1' <> '', 'version returned');
select pg_temp.expect_err(format($$select public.save_records(%L, jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000001', 6, 500, 500, '')))$$, :'shop'), 'GS411');
select pg_temp.check((select returned_at is not null and weight = 5 from public.sales), 'the return is kept');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000001', 6, 600, 600, :'v1', '{"returned_at":"2026-12-25T10:00:00Z"}')));
select pg_temp.check((select weight = 6 from public.sales), 'edit on the latest copy goes in');
-- a basket is whole or nothing
select pg_temp.expect_err(format($$select public.save_records(%L, jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000002', 5, 500, 500, 'new'), pg_temp.sale('11111111-0000-0000-0000-000000000003', 0, 500, 500, 'new')))$$, :'shop'), '23514');
select pg_temp.check((select count(*) = 1 from public.sales), 'no half basket');
-- received must be the payments; lira at its rate; change comes off
select pg_temp.expect_err(format($$select public.save_records(%L, jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000002', 5, 500, 400, 'new')))$$, :'shop'), '23514');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000002', 5, 90, 0, 'new') || jsonb_build_object('payments',
  '[{"method":"cash","currency":"SYP","amount":11500,"rate":115,"is_change":false},{"method":"cash","currency":"USD","amount":10,"rate":115,"is_change":true}]'::jsonb)));
select pg_temp.check((select count(*) = 2 from public.sale_payments where sale_id = '11111111-0000-0000-0000-000000000002'), 'lira and change');
-- exchange: sale + old gold together
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000004', 5, 500, 200, 'new', '{"exchange_id":"22222222-0000-0000-0000-000000000001"}')),
  '[{"id":"33333333-0000-0000-0000-000000000001","date":"2026-12-25","karat":18,"price":60,"weight":5,"total":300,"note":"x","exchange_id":"22222222-0000-0000-0000-000000000001"}]'::jsonb);
select pg_temp.check((select count(*) = 1 from public.purchases where total = 300), 'exchange saved with its old gold');
select pg_temp.expect_err(format($$insert into public.purchases (shop_id, karat, price, weight, total) values (%L, 21, 1, 0, 0)$$, :'shop'), '23514');
-- another shop
select pg_temp.expect_err($$select public.save_records(gen_random_uuid(), jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000009', 5, 500, 500, 'new')))$$, '42501');

-- staff: adds a sale (also sent twice), cannot edit
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000005', 5, 500, 500, 'new')));
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000005', 5, 500, 500, 'new')));
select pg_temp.expect_err(format($$select public.save_records(%L, jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000005', 7, 700, 700, '')))$$, :'shop'), '42501');
select pg_temp.expect_err(format($$select public.delete_customer(%L, gen_random_uuid())$$, :'shop'), '42501');
select pg_temp.expect_err($$select private.mark_deleted('sales', '11111111-0000-0000-0000-000000000005')$$, '42501');

-- ---------- delete keeps
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
insert into public.customers (id, shop_id, name) values ('44444444-0000-0000-0000-000000000001', :'shop', 'A'), ('44444444-0000-0000-0000-000000000002', :'shop', 'B');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000006', 5, 500, 500, 'new', '{"customer_id":"44444444-0000-0000-0000-000000000001","debt_usd":50}')));
insert into public.debt_payments (shop_id, customer_id, sale_id, amount_usd, amount) values (:'shop', '44444444-0000-0000-0000-000000000001', '11111111-0000-0000-0000-000000000006', 10, 10);
insert into public.customer_debts (shop_id, customer_id, date, amount_usd) values (:'shop', '44444444-0000-0000-0000-000000000001', '2026-12-25', 20);
select pg_temp.expect_err($$delete from public.customers where id = '44444444-0000-0000-0000-000000000001'$$, '23503');
select public.delete_customer(:'shop', '44444444-0000-0000-0000-000000000001');
select pg_temp.check((select count(*) = 0 from public.customers where name = 'A') and (select count(*) = 0 from public.debt_payments) and (select count(*) = 0 from public.customer_debts), 'gone from the apps');
insert into public.expenses (shop_id, category, amount_usd) values (:'shop', 'x', 5);
delete from public.expenses;  -- what an older app sends
delete from public.customers where name = 'B';
select pg_temp.check((select count(*) = 0 from public.expenses) and (select count(*) = 0 from public.customers), 'older app delete hides');
select pg_temp.expect_err(format($$select public.deleted_customers(%L)$$, :'shop'), '42501');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from public.expenses where deleted_at is not null) and (select count(*) = 2 from public.customers where deleted_at is not null)
  and (select count(*) = 1 from public.sale_payments where sale_id = '11111111-0000-0000-0000-000000000006'), 'every row is still there');
select pg_temp.check((select count(*) >= 5 from public.activity_log where action = 'delete' and details ->> 'soft' = 'true'), 'deletes are in the log');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
select pg_temp.check(jsonb_array_length(public.deleted_customers(:'shop')) = 2, 'developer lists deleted customers');
select public.restore_customer(:'shop', '44444444-0000-0000-0000-000000000001');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 1 from public.customers) and (select count(*) = 1 from public.debt_payments) and (select count(*) = 1 from public.customer_debts)
  and (select deleted_at is null from public.sales where id = '11111111-0000-0000-0000-000000000006'), 'restored with its records');
select pg_temp.reset();
-- removing the shop itself still works
delete from public.shops where id = :'shop';
select pg_temp.check((select count(*) = 0 from public.customers), 'shop removal really deletes');
select 'ALL OK v166';
