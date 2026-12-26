-- Scenario test for 20270115000000_v177_hub_clean_export.sql (run with supabase/tests/run.sh).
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

insert into public.developers (email) values ('dev@x.com') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000d1','dev@x.com', now());
insert into public.price_snapshots (shop_id, taken_at, source, gold, usd_buy, usd_sell) values
 (:'shop', now() - interval '200 days', 'sp_today', '{"21":{"usd_buy":1,"usd_sell":2}}', 1, 2),
 (:'shop', now() - interval '100 days', 'sp_today', '{"21":{"usd_buy":3,"usd_sell":4}}', 3, 4);
insert into public.customers (shop_id, name) values (:'shop', 'x');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format('select public.storage_clean(%L, 0, array[''prices''])', :'shop'), '42501');
select pg_temp.expect_err(format('select public.shop_export(%L)', :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.expect_err(format('select public.storage_clean(%L, 0, array[''sales''])', :'shop'), '22023');
select pg_temp.check((public.storage_clean(:'shop', 0, array['prices','logins','jobs']) ->> 'price_snapshots')::int >= 1, 'old prices cleared');
select pg_temp.check(jsonb_array_length(public.shop_export(:'shop') -> 'rows' -> 'customers') = 1, 'export holds the customer');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from public.price_snapshots where shop_id = :'shop'), 'the latest price stays');
select pg_temp.check((select count(*) = 1 from public.customers where shop_id = :'shop'), 'customers untouched');
select 'ALL OK';
