-- Scenario test for 20270110000000_v172_package_locks.sql (run with supabase/tests/run.sh).
-- A closed tool takes no new rows but keeps showing the old ones; workshops and
-- karats stop at their limit, what is already in use never does.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid, p_sess uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'session_id', p_sess, 'role','authenticated',
    'email', (select email from auth.users where id = p_sub))::text, false);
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


\ir ../migrations/20270110000000_v172_package_locks.sql
\ir ../migrations/20270110000000_v172_package_locks.sql
insert into public.developers (email) values ('dev@example.com') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b1','manager@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c2','sales2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000f1','viewer@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e1','owner2@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
insert into public.shops (name_ar, customer_no) values ('محل ثانٍ', 2) returning id as shop2 \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'manager@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'sales2@x.com', 'sales', '00000000-0000-0000-0000-0000000000c2', true),
  (:'shop', 'viewer@x.com', 'viewer', '00000000-0000-0000-0000-0000000000f1', true),
  (:'shop2', 'owner2@x.com', 'owner', '00000000-0000-0000-0000-0000000000e1', true);
set session_replication_role = origin;



select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', k, 'on') is not null, k || ' on') from unnest(array['cashbox','expenses','workshop','display_pieces']) k;
select pg_temp.check(public.admin_set_feature_released('workshop', true) is not null, 'workshop released');
select pg_temp.check((select count(*) = 5 from jsonb_array_elements(public.admin_features(:'shop2') -> 'features') f
  where f ->> 'key' in ('customers','zakat','reports','whatsapp','zatca') and (f ->> 'open')::boolean), 'open without a choice');
select pg_temp.reset();
insert into auth.sessions (id, user_id) values ('10000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a1') on conflict do nothing;

create or replace function pg_temp.owner() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1') $$;
create or replace function pg_temp.dev() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1') $$;
create or replace function pg_temp.sale(p_shop uuid, p_n int, p_karat int) returns void language sql as $$
  insert into public.sales (id, shop_id, date, karat, price, weight, created_by)
  values (('60000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid, p_shop, current_date, p_karat, 100, 1, (select auth.uid())) $$;

-- open: everything is written
select pg_temp.owner();
insert into public.customers (id, shop_id, name) values ('70000000-0000-0000-0000-000000000001', :'shop', 'عميل');
insert into public.expenses (shop_id, category, amount_usd) values (:'shop', 'إيجار', 5);
insert into public.customer_debts (shop_id, customer_id, amount_usd) values (:'shop', '70000000-0000-0000-0000-000000000001', 9);
select public.sync_changes(:'shop') ->> 'scope' as scope1 \gset

-- closed: read, not written
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', k, 'off') is not null, k || ' off') from unnest(array['cashbox','expenses','customers']) k;
select pg_temp.owner();
select pg_temp.check((select count(*) = 1 from public.customers) and (select count(*) = 1 from public.expenses) and (select count(*) = 1 from public.customer_debts), 'old rows still read');
select pg_temp.expect_err(format('insert into public.customers (shop_id, name) values (%L, ''x'')', :'shop'), '42501');
select pg_temp.expect_err(format('insert into public.expenses (shop_id, category, amount_usd) values (%L, ''x'', 1)', :'shop'), '42501');
select pg_temp.expect_err(format('insert into public.customer_debts (shop_id, customer_id, amount_usd) values (%L, ''70000000-0000-0000-0000-000000000001'', 1)', :'shop'), '42501');
select pg_temp.expect_err(format('insert into public.debt_payments (shop_id, customer_id, amount_usd) values (%L, ''70000000-0000-0000-0000-000000000001'', 1)', :'shop'), '42501');
select pg_temp.expect_err(format('insert into public.cash_closes (shop_id) values (%L)', :'shop'), '42501');
update public.customers set name = 'y';
delete from public.expenses;
select pg_temp.check((select name = 'عميل' from public.customers) and (select count(*) = 1 from public.expenses), 'nothing changed or deleted');
select pg_temp.check(public.sync_changes(:'shop') ->> 'scope' <> :'scope1', 'devices read everything again');
select pg_temp.sale(:'shop', 1, 21);
select pg_temp.check((select count(*) = 1 from public.sales), 'selling is not touched');

-- open again
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', k, 'on') is not null, k || ' on again') from unnest(array['cashbox','expenses','customers']) k;
select pg_temp.owner();
insert into public.expenses (shop_id, category, amount_usd) values (:'shop', 'x', 1);

-- karats
select pg_temp.check(public.my_features() -> 'karats' = 'null'::jsonb, 'app: no limit, no list');
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature_limits(:'shop', 'shop_limits', null, '{"karats": 2}') is not null, 'two karats');
select pg_temp.check(public.admin_set_feature_limits(:'shop', 'workshop', null, '{"workshops": 1}') is not null, 'one workshop');
select pg_temp.owner();
select pg_temp.sale(:'shop', 2, 18);
select pg_temp.check(public.my_features() -> 'karats' = '[18, 21]'::jsonb and public.my_features() -> 'limits' -> 'shop_limits' = '{"karats": 2}'::jsonb, 'app: karats in use and the limit');
select pg_temp.expect_err(format('select pg_temp.sale(%L, 3, 24)', :'shop'), 'P0001');
select pg_temp.expect_err(format('insert into public.display_pieces (shop_id, name, category, karat, weight) values (%L, ''x'', ''rings'', 24, 1)', :'shop'), 'P0001');
select pg_temp.sale(:'shop', 4, 21);
select pg_temp.expect_err('update public.sales set karat = 24 where id = ''60000000-0000-0000-0000-000000000004''', 'P0001');
update public.sales set karat = 24 where id = '60000000-0000-0000-0000-000000000002';
select pg_temp.check((select count(*) = 1 from public.sales where karat = 24), 'the only sale of a karat may change to another');
insert into public.purchases (shop_id, date, karat, price, weight, total) values (:'shop', current_date, 14, 50, 1, 50);
select pg_temp.check((select count(*) = 1 from public.purchases), 'old gold of any karat is bought');

-- workshops
insert into public.workshops (id, shop_id, name) values ('80000000-0000-0000-0000-000000000001', :'shop', 'و1');
select pg_temp.expect_err(format('insert into public.workshops (shop_id, name) values (%L, ''و2'')', :'shop'), 'P0001');
insert into public.workshops (id, shop_id, name) values ('80000000-0000-0000-0000-000000000001', :'shop', 'و1 معدّلة') on conflict (id) do update set name = excluded.name;
update public.workshops set deleted_at = now();
insert into public.workshops (shop_id, name) values (:'shop', 'و2');
select pg_temp.check((select count(*) = 1 from public.workshops where deleted_at is null), 'a removed workshop frees its place');
select pg_temp.reset();
select 'ALL OK v172';
