-- Scenario test for 20270129000000_v191_developer_hidden.sql (run with supabase/tests/run.sh).
-- A developer who is also an owner member stays out of what the shop's people read.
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

\ir ../migrations/20270129000000_v191_developer_hidden.sql
\ir ../migrations/20270129000000_v191_developer_hidden.sql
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
create or replace function pg_temp.owner() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1') $$;
create or replace function pg_temp.dev() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1') $$;
create or replace function pg_temp.manager() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-0000000000b1') $$;
create or replace function pg_temp.seller() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-0000000000c1') $$;
-- the developer is also an owner member of the shop
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'dev@example.com', 'owner', '00000000-0000-0000-0000-0000000000d1', true);
insert into public.shop_features (shop_id, feature, state) values
  (:'shop', 'staff_chat', 'on'), (:'shop', 'support_staff', 'on');
set session_replication_role = origin;
select id as dev_member from public.members where email = 'dev@example.com' \gset
select id as sales_member from public.members where email = 'sales@x.com' \gset
insert into public.support_messages (shop_id, user_id, email, body, from_developer)
  values (:'shop', '00000000-0000-0000-0000-0000000000d1', 'dev@example.com', 'from support', true),
         (:'shop', '00000000-0000-0000-0000-0000000000a1', 'owner@x.com', 'from owner', false);
select pg_temp.check(not private.chat_allowed(:'sales_member', :'dev_member'), 'staff cannot write to the developer');
select pg_temp.check(not private.chat_allowed(:'dev_member', :'sales_member'), 'the developer has no staff chat');
select pg_temp.seller();
select pg_temp.check(public.chat_state(:'shop')::text not like '%"dev"%', 'not named in the staff chat');
select pg_temp.check(public.chat_state(:'shop')::text like '%"owner"%', 'the real owner still is');
select pg_temp.check((select count(*) = 0 from public.members where email = 'dev@example.com'), 'no member row for staff');
select pg_temp.owner();
select pg_temp.check(public.support_thread(:'shop')::text not like '%dev@example.com%', 'support lines carry no developer e-mail');
select pg_temp.check(public.support_thread(:'shop')::text like '%owner@x.com%', 'the shop keeps its own e-mail');
select pg_temp.check((select count(*) = 0 from public.members where email = 'dev@example.com'), 'no member row for the owner');
select pg_temp.check((select count(*) = 0 from public.activity_log where email = 'dev@example.com' or coalesce(details->'new'->>'email', details->'old'->>'email') = 'dev@example.com'), 'no activity of his for the owner');
select pg_temp.check(public.owner_join_requests(:'shop')::text not like '%dev@example.com%', 'not among requests');
select 'ALL OK';
