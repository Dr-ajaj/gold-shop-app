-- Scenario test for 20261217000000_v148_plan_switches.sql (run with supabase/tests/run.sh).
-- Existing shops keep everything; a new shop follows its plan (basic: both
-- switches closed + 1 employee; full: open + no limit); hub overrides win;
-- owners cannot change plan / limit; server prices dropped while closed.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'session_id', gen_random_uuid(), 'role','authenticated',
    'email', (select email from auth.users where id = p_sub))::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin perform set_config('role', 'postgres', false); perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.expect_err(p_sql text, p_state text, p_msg text default null) returns text language plpgsql as $$
begin
  execute p_sql;
  raise exception 'EXPECTED ERROR % but succeeded: %', p_state, p_sql;
exception when others then
  if sqlstate <> p_state or (p_msg is not null and sqlerrm <> p_msg) then
    raise exception 'EXPECTED % % got % (%) for %', p_state, p_msg, sqlstate, sqlerrm, p_sql; end if;
  return 'ok ' || p_state || ' ' || sqlerrm;
end $$;
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;

select id as shop from public.shops \gset
-- existing shop: marked on the first run
select pg_temp.check((select staff_limit_set and staff_limit is null from public.shops where id = :'shop'), 'existing shop: no staff limit');
select pg_temp.check(private.feature_open(:'shop', 'auto_prices') and private.feature_open(:'shop', 'settings_tools'), 'existing shop keeps both switches');

-- run twice: nothing reset
set session_replication_role = replica; update public.shops set staff_limit = 3 where id = :'shop'; set session_replication_role = origin;
\ir ../migrations/20261217000000_v148_plan_switches.sql
select pg_temp.check((select staff_limit = 3 from public.shops where id = :'shop'), 'run twice keeps the developer limit');
select pg_temp.check((select count(*) = 7 from public.features where key in ('scrap','workshop','custom_orders','repairs','price_alerts','auto_prices','settings_tools')), 'seven switches');
set session_replication_role = replica; update public.shops set staff_limit = null where id = :'shop'; set session_replication_role = origin;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dr.mohammedajaj@gmail.com', now()),
 ('00000000-0000-0000-0000-0000000000a2','owner2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000a3','owner3@x.com', now());
insert into public.shops (name_ar, customer_no, plan) values ('محل عادي', 2, 'basic') returning id as basic \gset
insert into public.shops (name_ar, customer_no, plan) values ('محل كامل', 3, 'full') returning id as full \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'basic', 'owner2@x.com', 'owner', '00000000-0000-0000-0000-0000000000a2', true),
  (:'full', 'owner3@x.com', 'owner', '00000000-0000-0000-0000-0000000000a3', true);
set session_replication_role = origin;

-- ---------- plan defaults ----------
select pg_temp.check(not private.feature_open(:'basic', 'auto_prices') and not private.feature_open(:'basic', 'settings_tools'), 'basic: both closed');
select pg_temp.check(private.feature_open(:'full', 'auto_prices') and private.feature_open(:'full', 'settings_tools'), 'full: both open');
select pg_temp.check(private.staff_limit(:'basic') = 1 and private.staff_limit(:'full') is null, 'limits: basic 1, full none');

-- ---------- my_features for the basic owner ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2');
select pg_temp.check((select (j->'known') ? 'auto_prices' and not ((j->'open') ? 'auto_prices')
  and (j->'staff'->>'limit')::int = 1 and (j->'staff'->>'used')::int = 0 from (select public.my_features() j) x), 'my_features: known, closed, staff 1/0');

-- ---------- staff limit enforced ----------
insert into public.members (shop_id, email, role, active) values (:'basic', 'emp1@x.com', 'sales', true);
select pg_temp.expect_err(format($q$insert into public.members (shop_id, email, role, active) values (%L, 'emp2@x.com', 'sales', true)$q$, :'basic'), 'P0001', 'staff_limit_reached');
-- an inactive one is fine, activating it is not
insert into public.members (shop_id, email, role, active) values (:'basic', 'emp2@x.com', 'sales', false);
select pg_temp.expect_err(format($q$update public.members set active = true where shop_id = %L and email = 'emp2@x.com'$q$, :'basic'), 'P0001', 'staff_limit_reached');
-- editing the existing employee is fine
update public.members set role = 'manager' where shop_id = :'basic' and email = 'emp1@x.com';
select pg_temp.check((select role = 'manager' from public.members where shop_id = :'basic' and email = 'emp1@x.com'), 'existing employee still editable');

-- ---------- owner cannot change plan / limit ----------
select pg_temp.expect_err(format($q$update public.shops set plan = 'full' where id = %L$q$, :'basic'), '42501');
select pg_temp.expect_err(format($q$update public.shops set staff_limit = 9, staff_limit_set = true where id = %L$q$, :'basic'), '42501');
select pg_temp.expect_err(format($q$select public.admin_set_staff_limit(%L, 5)$q$, :'basic'), '42501');
select pg_temp.expect_err(format($q$select public.admin_staff_limit(%L)$q$, :'basic'), '42501');
select pg_temp.reset();

-- ---------- developer ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_staff_limit(:'basic') = 1, 'hub reads 1');
select pg_temp.check((public.admin_set_staff_limit(:'basic', 2)->'staff'->>'limit')::int = 2, 'hub sets 2');
select pg_temp.reset();
update public.members set active = true where shop_id = :'basic' and email = 'emp2@x.com';
select pg_temp.check(private.staff_used(:'basic') = 2, 'second employee activated after raise');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_set_staff_limit(:'basic', null)->'staff'->>'limit') is null, 'hub sets no limit');
select pg_temp.check((public.admin_reset_staff_limit(:'basic')->'staff'->>'limit')::int = 1, 'hub resets to plan default');
select pg_temp.check((select (j->'staff'->>'used')::int = 2 and not (j->'staff'->>'custom')::boolean from (select public.admin_features(:'basic') j) x), 'lower limit keeps existing employees');
select pg_temp.check(public.admin_set_feature(:'basic', 'auto_prices', 'on') is not null, 'hub opens auto prices for basic');
select pg_temp.check(public.admin_set_plan(:'basic', 'full') is not null, 'developer can still set plan');
select pg_temp.reset();
select pg_temp.check(private.staff_limit(:'basic') is null and private.feature_open(:'basic', 'settings_tools'), 'basic → full opens everything');

-- ---------- server prices dropped while closed ----------
insert into public.price_snapshots (shop_id, source, gold) values (:'full', 'sp_today', '{}');
set session_replication_role = replica; update public.shops set plan = 'basic' where id = :'full'; set session_replication_role = origin;
delete from public.shop_features where shop_id = :'full';
insert into public.price_snapshots (shop_id, source, gold) values (:'full', 'sp_today', '{}'), (:'full', 'manual', '{}');
select pg_temp.check((select count(*) = 2 from public.price_snapshots where shop_id = :'full'), 'closed: fetched price dropped, manual kept');
select pg_temp.check((select count(*) = 1 from public.price_snapshots where shop_id = :'full' and source = 'sp_today'), 'only the earlier fetched one');

select 'ALL OK';
