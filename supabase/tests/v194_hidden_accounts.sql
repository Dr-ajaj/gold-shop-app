-- Scenario test for 20270201000000_v194_hidden_accounts.sql (run with supabase/tests/run.sh).
-- The hidden test owner stays out of what the shop's people read, with no developer rights.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid, p_sess uuid) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', false);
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
-- the account is there before the file runs (gold-saudi), so the file hides it
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d2','owner@saudi.test', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
\ir ../migrations/20270201000000_v194_hidden_accounts.sql
\ir ../migrations/20270201000000_v194_hidden_accounts.sql
select pg_temp.check((select count(*) = 1 from public.hidden_accounts), 'hidden once, run twice');
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'owner@saudi.test', 'owner', '00000000-0000-0000-0000-0000000000d2', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'staff_chat', 'on');
insert into public.activity_log (shop_id, user_id, email, action, entity) values
  (:'shop', '00000000-0000-0000-0000-0000000000d2', 'owner@saudi.test', 'login', null),
  (:'shop', '00000000-0000-0000-0000-0000000000a1', 'owner@x.com', 'login', null);
update public.shops set plan = 'trial', license_type = 'until', license_until = current_date + 7;
set session_replication_role = origin;
select id as test_member from public.members where email = 'owner@saudi.test' \gset
select id as sales_member from public.members where email = 'sales@x.com' \gset
select id as real_owner from public.members where email = 'owner@x.com' \gset
create or replace function pg_temp.owner() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1') $$;
create or replace function pg_temp.tester() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2', '10000000-0000-0000-0000-0000000000d2') $$;
create or replace function pg_temp.seller() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-0000000000c1') $$;
select pg_temp.check(not private.chat_allowed(:'sales_member', :'test_member'), 'staff cannot write to the hidden owner');
select pg_temp.check(private.chat_allowed(:'sales_member', :'real_owner'), 'staff still write to the real owner');
select pg_temp.owner();
select pg_temp.check((select count(*) = 0 from public.members where email = 'owner@saudi.test'), 'not in the real owner''s staff list');
select pg_temp.check((select count(*) = 1 from public.members where email = 'sales@x.com'), 'the staff still are');
select pg_temp.check((select count(*) = 0 from public.activity_log where email = 'owner@saudi.test'), 'not in the activity log');
select pg_temp.check((select count(*) = 1 from public.activity_log where email = 'owner@x.com'), 'the owner''s own lines still are');
delete from public.members where id = :'test_member';
update public.members set active = false where id = :'test_member';
select pg_temp.reset();
select pg_temp.check((select active from public.members where id = :'test_member'), 'the real owner cannot remove or stop it');
select pg_temp.seller();
select pg_temp.check(public.chat_state(:'shop')::text not like '%saudi.test%', 'not a chat contact');
select pg_temp.tester();
select pg_temp.check(not private.is_developer(), 'no developer rights');
select pg_temp.check((select count(*) = 1 from public.members where email = 'owner@saudi.test'), 'it still sees its own row');
select pg_temp.check((select count(*) = 1 from public.activity_log where email = 'owner@saudi.test'), 'and its own lines');
select pg_temp.check(private.license_json(:'shop')->>'plan' = 'trial', 'the plan comes with the license');
select pg_temp.check(public.server_version() = 194, 'server 194');
select 'ALL OK';
