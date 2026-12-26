-- Scenario test for 20261226000000_v157_device_approval.sql (run with supabase/tests/run.sh).
-- Off changes nothing; on: known devices keep working, a new browser waits,
-- limits hold, an owner lock shuts every device, the developer outranks.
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

-- off (default): any device works, nothing is listed as waiting
:o1
select public.register_device('owner-phone-00000001', 'android', 'Pixel', 40);
insert into public.customers (shop_id, name) values (:'shop', 'c');
:s1
select public.register_device('sales-phone-00000001');
select pg_temp.check((select count(*) = 1 from public.customers), 'off: staff reads');
select pg_temp.check(public.access_status()->>'device_state' = 'ok', 'off: state ok');
:x1
select pg_temp.check((select count(*) = 1 from public.customers), 'off: old build without device id reads');

-- only the developer switches it
:o1
select pg_temp.expect_err($$select public.admin_set_device_rules('$$ || :'shop' || $$', true)$$, '42501');
select pg_temp.expect_err($$select * from public.device_approvals$$, '42501');
select pg_temp.expect_err($$select * from public.shop_device_rules$$, '42501');
:dv
select public.access_status() \g /dev/null
select pg_temp.check((public.admin_shop_devices(:'shop')->>'without_device')::int = 0, 'counts nobody before they are seen');
:x1
select public.access_status() \g /dev/null
:dv
select pg_temp.check((public.admin_shop_devices(:'shop')->>'without_device')::int = 1, 'warns: one member has no device id');
select pg_temp.check(jsonb_array_length(public.admin_set_device_rules(:'shop', true, 2, 1, 3)->'devices') = 2, 'turning on approves the devices in use');

-- on: known devices work, the rest do not
:o1
select pg_temp.check((select count(*) = 1 from public.customers), 'on: owner keeps working');
:s1
select pg_temp.check((select count(*) = 1 from public.customers), 'on: staff keeps working');
select pg_temp.expect_err($$select public.owner_devices('$$ || :'shop' || $$')$$, '42501');
:x1
select pg_temp.check((select count(*) = 0 from public.customers), 'on: no device id, no data');
select pg_temp.check(public.access_status()->>'device_state' = 'unregistered', 'on: told to update');

-- cleared browser / other browser = new device id
:s2
select pg_temp.check((select count(*) = 0 from public.customers), 'new browser before registering: nothing');
select public.register_device('sales-browser-000002', 'web');
select pg_temp.check((select count(*) = 0 from public.customers), 'new browser waits: reads nothing');
select pg_temp.expect_err($$insert into public.customers (shop_id, name) values ('$$ || :'shop' || $$', 'no')$$, '42501');
select pg_temp.check(public.access_status()->>'device_state' = 'pending' and (public.access_status()->'member'->>'blocked_by_developer')::boolean, 'new browser: waiting screen, old apps too');
select pg_temp.check(public.log_auth_event('email','web','web','1') = '{"outcome":"denied_blocked","detail":"device_pending"}'::jsonb, 'log: a waiting device is a refused sign-in (v174)');
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','sales-browser-000002') || $$', true)$$, '42501');

-- owner decides, limits hold, ids are not shown
:o1
select pg_temp.check(public.owner_devices(:'shop')::text not like '%sales-browser%', 'device ids are never listed');
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','sales-browser-000002') || $$', true)$$, 'P0001');
select public.owner_decide_device(pg_temp.dev(:'shop','sales-phone-00000001'), false) \g /dev/null
select public.owner_decide_device(pg_temp.dev(:'shop','sales-browser-000002'), true) \g /dev/null
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','owner-phone-00000001') || $$', false)$$, 'P0001');
:s1
select pg_temp.check((select count(*) = 0 from public.customers), 'old phone blocked by the owner');
:s2
select pg_temp.check((select count(*) = 1 from public.customers), 'approved browser works');
select pg_temp.check(public.log_auth_event('email','web','web','1')->>'outcome' = 'success', 'log: success once approved (v174)');

-- account lock: every device, approved or not
:o1
select public.owner_lock_member(:'sales', true);
select pg_temp.expect_err($$select public.owner_lock_member('$$ || :'own' || $$', true)$$, '42501');
:s2
select pg_temp.check((select count(*) = 0 from public.customers), 'locked account: approved browser shut');
select pg_temp.check(public.access_status()->>'device_state' = 'owner_locked', 'locked account: told why');
with u as (update public.members set locked_by_owner = false returning 1) select pg_temp.check(count(*) = 0, 'staff cannot unlock themself') from u;
:o1
select public.owner_lock_member(:'sales', false);
:s2
select pg_temp.check((select count(*) = 1 from public.customers), 'unlocked: back');

-- the owner's second device waits too; the owner approves it from the first
:o2
select public.register_device('owner-laptop-0000002', 'windows');
select pg_temp.check((select count(*) = 0 from public.customers), 'owner new device waits');
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','owner-laptop-0000002') || $$', true)$$, '42501');
:o1
select public.owner_decide_device(pg_temp.dev(:'shop','owner-laptop-0000002'), true) \g /dev/null
-- shop limit 3: owner ×2 + sales browser are in
:x1
select public.register_device('other-phone-00000001', 'android', '', 40, 'hw-0123456789abcdef');
:o1
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','other-phone-00000001') || $$', true)$$, 'P0001');
-- the developer may pass the limit
:dv
select public.admin_decide_device(pg_temp.dev(:'shop','other-phone-00000001'), true) \g /dev/null
:x1
select pg_temp.check((select count(*) = 1 from public.customers), 'developer approves over the limit');

-- developer block: owner can't undo; a reinstall on the same phone stays blocked
:dv
select public.admin_decide_device(pg_temp.dev(:'shop','other-phone-00000001'), false) \g /dev/null
:o1
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','other-phone-00000001') || $$', true)$$, '42501');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2','10000000-0000-0000-0000-0000000000e2');
select public.register_device('other-phone-reinstall', 'android', '', 40, 'hw-0123456789abcdef');
select pg_temp.check(public.access_status()->>'device_state' = 'blocked', 'reinstall on a blocked phone: still blocked');
:dv
select public.admin_set_device_block('sales-browser-000002', true, 'x') \g /dev/null
:o1
select pg_temp.expect_err($$select public.owner_decide_device('$$ || pg_temp.dev(:'shop','sales-browser-000002') || $$', true)$$, '42501');

-- clearing data again and again (each time a new sign-in) does not flood the list
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000001');
select public.register_device('sales-clear-00000001');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000002');
select public.register_device('sales-clear-00000002');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000003');
select public.register_device('sales-clear-00000003');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000004');
select public.register_device('sales-clear-00000004');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000005');
select public.register_device('sales-clear-00000005');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000006');
select public.register_device('sales-clear-00000006');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000007');
select public.register_device('sales-clear-00000007');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000008');
select public.register_device('sales-clear-00000008');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','20000000-0000-0000-0000-000000000009');
select public.register_device('sales-clear-00000009');
select pg_temp.reset();
select pg_temp.check((select count(*) = 5 from public.device_approvals where status = 'pending'), 'at most 5 waiting per person');
-- helpers stay closed
select pg_temp.check(not has_function_privilege('authenticated', 'private.decide_device(uuid,boolean,boolean)', 'execute')
  and not has_function_privilege('authenticated', 'private.signup_candidate_email(uuid,uuid)', 'execute'), 'helpers stay closed');
select pg_temp.check(not has_function_privilege('anon', 'public.register_device(text,text,text,integer,text)', 'execute'), 'anon cannot register');

-- off again: back to normal
:dv
select public.admin_set_device_rules(:'shop', false) \g /dev/null
:s1
select pg_temp.check((select count(*) = 1 from public.customers), 'off: open again');
select pg_temp.reset();

-- a new shop: the owner's first device opens by itself, the first employee's does not
delete from public.device_approvals; delete from public.shop_device_rules;
delete from public.client_sessions; delete from public.client_devices;
:dv
select public.admin_set_device_rules(:'shop', true) \g /dev/null
:s1
select public.register_device('sales-first-00000001');
select pg_temp.check((select count(*) = 0 from public.customers), 'first employee device waits');
:o1
select public.register_device('owner-first-00000001');
select pg_temp.check((select count(*) = 1 from public.customers), 'owner first device opens');
select pg_temp.reset();
\echo ALL OK
