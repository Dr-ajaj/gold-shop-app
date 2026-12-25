-- Scenario test for v172_restore_deleted (run with supabase/tests/run.sh).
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

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000001', 5, 500, 500, 'new')));
insert into public.expenses (id, shop_id, date, category, amount_usd) values ('22222222-0000-0000-0000-000000000001', :'shop', '2026-12-25', 'x', 8);
delete from public.sales where id = '11111111-0000-0000-0000-000000000001';
delete from public.expenses where id = '22222222-0000-0000-0000-000000000001';
select pg_temp.reset();
select id as ls from public.activity_log where entity = 'sales' and action = 'delete' \gset
select id as le from public.activity_log where entity = 'expenses' and action = 'delete' \gset
select pg_temp.check((select details -> 'row' ->> 'weight' from public.activity_log where id = :'ls') is not null, 'the log says what was deleted');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
select pg_temp.expect_err(format($$select public.restore_deleted(%L, %L)$$, :'shop', :'ls'), '42501');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select public.restore_deleted(:'shop', :'ls');
select public.restore_deleted(:'shop', :'le');
select pg_temp.check((select count(*) = 1 from public.sales where deleted_at is null), 'sale is back');
select pg_temp.check((select count(*) = 1 from public.expenses), 'expense is back');
select pg_temp.expect_err(format($$select public.restore_deleted(%L, %L)$$, :'shop', :'ls'), 'P0002');
-- after three days there is no way back
delete from public.expenses where id = '22222222-0000-0000-0000-000000000001';
select pg_temp.reset();
set session_replication_role = replica;
update public.expenses set deleted_at = now() - interval '3 days 1 minute';
set session_replication_role = origin;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($$select public.restore_deleted(%L, %L)$$, :'shop', :'le'), 'GS412');
-- a customer comes back with their records; a record not without its customer
insert into public.customers (id, shop_id, name) values ('33333333-0000-0000-0000-000000000001', :'shop', 'c');
select public.save_records(:'shop', jsonb_build_array(pg_temp.sale('11111111-0000-0000-0000-000000000002', 5, 500, 500, 'new', '{"customer_id":"33333333-0000-0000-0000-000000000001"}')));
select public.delete_customer(:'shop', '33333333-0000-0000-0000-000000000001');
select pg_temp.reset();
select id as lc from public.activity_log where entity = 'customers' and action = 'delete' \gset
select id as l2 from public.activity_log where entity = 'sales' and action = 'delete' and entity_id = '11111111-0000-0000-0000-000000000002' \gset
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($$select public.restore_deleted(%L, %L)$$, :'shop', :'l2'), 'GS413');
select public.restore_deleted(:'shop', :'lc');
select pg_temp.check((select count(*) = 1 from public.customers) and (select deleted_at is null from public.sales where id = '11111111-0000-0000-0000-000000000002'), 'customer and sale are back');
