-- Scenario test for 20261227000000_v158_activity_log.sql (run with supabase/tests/run.sh).
\set ON_ERROR_STOP 1
-- created by a migration the local server may skip (needs the http extension)
create table if not exists public.price_fetch_log (shop_id uuid, at timestamptz);
create schema if not exists cron;
create table if not exists cron.job_run_details (end_time timestamptz);
create or replace function pg_temp.as_user(p_sub uuid, p_sess uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'session_id', p_sess, 'role','authenticated')::text, false);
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

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active)
  values (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select gen_random_uuid() as sale \gset
insert into public.sales (id, shop_id, karat, price, weight, received_usd) values (:'sale', :'shop', 21, 100, 5, 500);
insert into public.sale_payments (shop_id, sale_id, method, currency, amount) values (:'shop', :'sale', 'cash', 'USD', 500);
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'sale_payments' and action = 'add'), 'payment logged');
-- saved again unchanged: no new rows
delete from public.sale_payments where sale_id = :'sale';
insert into public.sale_payments (shop_id, sale_id, method, currency, amount) values (:'shop', :'sale', 'cash', 'USD', 500);
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'sale_payments'), 'unchanged resave adds nothing');
delete from public.sale_payments where sale_id = :'sale';
insert into public.sale_payments (shop_id, sale_id, method, currency, amount) values (:'shop', :'sale', 'cash', 'USD', 400);
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'sale_payments' and action = 'delete'), 'changed amount keeps the old line');
insert into public.cash_closes (shop_id, note) values (:'shop', 'x');
insert into public.shop_settings (shop_id, key, value) values (:'shop', 'test_key', '1');
update public.shop_settings set value = '2' where key = 'test_key';
insert into public.stock_opening (shop_id, karat, grams) values (:'shop', 9, 1);
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'cash_closes'), 'cash close logged');
select pg_temp.check((select count(*) = 2 from public.activity_log where entity = 'shop_settings' and action in ('add','edit') and (details #>> '{new,key}' = 'test_key' or details -> 'changed' ? 'value')), 'settings logged');
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'stock_opening'), 'opening stock logged');
-- the owner cannot remove log rows, directly or through the two buttons
delete from public.activity_log;
select pg_temp.check((select count(*) > 5 from public.activity_log), 'owner delete removes nothing');
select pg_temp.reset();
update public.activity_log set at = now() - interval '400 days' where entity = 'cash_closes';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.storage_prune(:'shop', 30) \g /dev/null
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'cash_closes' and action = 'add'), 'owner prune keeps the log');
-- v202: «تصفير كامل» is the developer's alone; the owner is refused and nothing goes.
select count(*) as before from public.activity_log \gset
select pg_temp.expect_err(format('select public.storage_reset(%L, ''RESET'')', :'shop'), '42501');
select pg_temp.check((select count(*) = :before from public.activity_log), 'owner reset refused, the log stays');
-- the developer still can
select pg_temp.reset();
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now());
insert into public.developers (email) values ('dev@example.com') on conflict do nothing;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select public.storage_reset(:'shop', 'RESET') \g /dev/null
select pg_temp.reset();
select pg_temp.check((select count(*) <= 1 from public.activity_log where shop_id = :'shop'), 'developer reset clears the log');
select pg_temp.check((select count(*) = 0 from public.sales), 'reset still clears sales');
select 'ALL OK v158';
