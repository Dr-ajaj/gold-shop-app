-- Scenario test for v176 (run with supabase/tests/run.sh): turning the
-- protection on recognises the browsers already in use.
\set ON_ERROR_STOP 1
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

create or replace function pg_temp.dev(p_shop uuid, p_label text) returns uuid language sql security definer as
 $$ select a.id from public.device_approvals a where a.shop_id = p_shop and a.device_id = p_label $$;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c2','other@x.com', now()),
 ('00000000-0000-0000-0000-0000000000d1','boss@x.com', now());
insert into public.developers (email) values ('boss@x.com') on conflict do nothing;
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'other@x.com', 'sales', '00000000-0000-0000-0000-0000000000c2', true);
set session_replication_role = origin;
select id as sales from public.members where email = 'sales@x.com' \gset
select id as own from public.members where email = 'owner@x.com' \gset
\set o1 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000a1'',''10000000-0000-0000-0000-0000000000a1'');'
\set o2 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000a1'',''10000000-0000-0000-0000-0000000000a2'');'
\set s1 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000c1'',''10000000-0000-0000-0000-0000000000c1'');'
\set s2 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000c1'',''10000000-0000-0000-0000-0000000000c2'');'
\set s3 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000c1'',''10000000-0000-0000-0000-0000000000c3'');'
\set x1 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000c2'',''10000000-0000-0000-0000-0000000000e1'');'
\set dv 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000d1'',''10000000-0000-0000-0000-0000000000d1'');'

insert into public.customers (shop_id, name) values (:'shop', 'c');
-- old build: signed in before the protection, a new id on every load
:o1
select public.register_device('owner-browser-000001', 'web');
:s1
select public.register_device('sales-oldload-000001', 'web');
:dv
select public.admin_set_device_rules(:'shop', true) \g /dev/null
:s1
select pg_temp.check((select count(*) = 1 from public.customers), 'in use before: works after turning on');
select public.register_device('sales-lasting-00002', 'web');
select pg_temp.check((select count(*) = 1 from public.customers), 'same sign-in, new lasting id: still works');
reset role;
select pg_temp.check((select count(*) = 1 from public.device_approvals where user_id = '00000000-0000-0000-0000-0000000000c1'), 'and is one line, not two');
-- another browser with the password is still asked about
:s2
select public.register_device('sales-stranger-00003', 'web');
select pg_temp.check((select count(*) = 0 from public.customers), 'a new sign-in waits');
:dv
select public.admin_set_device_rules(:'shop', false) \g /dev/null
select public.admin_set_device_rules(:'shop', true) \g /dev/null
:s2
select pg_temp.check((select count(*) = 0 from public.customers), 'off and on without using it: still waits');
:dv
select public.admin_set_device_rules(:'shop', false) \g /dev/null
:s2
select public.register_device('sales-stranger-00003', 'web');
:dv
select public.admin_set_device_rules(:'shop', true) \g /dev/null
:s2
select pg_temp.check((select count(*) = 1 from public.customers), 'used while it was off: recognised');
-- a block follows the browser to its next id
:dv
select public.admin_decide_device(pg_temp.dev(:'shop','sales-lasting-00002'), false) \g /dev/null
:s1
select public.register_device('sales-nextid-000004', 'web');
select pg_temp.check((select count(*) = 0 from public.customers), 'blocked browser with a new id: refused');
:s3
select public.register_device('sales-private-00005', 'web');
select pg_temp.check((select count(*) = 0 from public.customers), 'and so is a private window');
:dv
select public.admin_set_device_rules(:'shop', false) \g /dev/null
select public.admin_set_device_rules(:'shop', true) \g /dev/null
:s1
select pg_temp.check((select count(*) = 0 from public.customers), 'off and on does not lift a block');
select 'ALL OK';
