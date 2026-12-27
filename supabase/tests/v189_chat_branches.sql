-- Scenario test for 20270127000000_v189_chat_branches.sql (run with supabase/tests/run.sh).
-- A manager writes with the staff of his branch only.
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

\ir ../migrations/20270127000000_v189_chat_branches.sql
\ir ../migrations/20270127000000_v189_chat_branches.sql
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
create or replace function pg_temp.sale(p_shop uuid, p_n int) returns jsonb language sql as $$
  select public.save_records(p_shop, jsonb_build_array(jsonb_build_object('base', 'new', 'row', jsonb_build_object('id', ('60000000-0000-0000-0000-' || lpad(p_n::text, 12, '0')), 'date', current_date, 'karat', 21, 'price', 100, 'weight', 1, 'received_usd', 110),
    'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'currency', 'USD', 'amount', 110))))) $$;
delete from public.shop_features where shop_id = :'shop';
select id as m_mgr from public.members where email = 'manager@x.com' \gset
select id as m_sal from public.members where email = 'sales@x.com' \gset

select id as m_sal2 from public.members where email = 'sales2@x.com' \gset
create or replace function pg_temp.people(p_shop uuid) returns text language sql as $$
  select coalesce(string_agg(x ->> 'name', ',' order by x ->> 'name'), '') from jsonb_array_elements(public.chat_state(p_shop) -> 'people') x $$;
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', 'staff_chat', 'on') is not null, 'chat on');
select pg_temp.manager();
select pg_temp.people(:'shop') as before \gset
select pg_temp.check(:'before' like '%owner%' and :'before' like '%sales,sales2%', 'no branches: the owner and all the staff, as before');
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', 'branches', 'on') is not null, 'branches on');
select pg_temp.manager();
select pg_temp.check(pg_temp.people(:'shop') = :'before', 'open and none added yet: the same');
select pg_temp.owner();
insert into public.branches (id, shop_id, name, main) values ('b0000000-0000-0000-0000-000000000001', :'shop', 'العليا', true), ('b0000000-0000-0000-0000-000000000002', :'shop', 'الملز', false);
select pg_temp.people(:'shop') as owner_sees \gset
insert into public.branch_staff (id, shop_id, branch_id) values (:'m_sal2', :'shop', 'b0000000-0000-0000-0000-000000000002');
select pg_temp.manager();
select pg_temp.check(pg_temp.people(:'shop') like '%sales%' and pg_temp.people(:'shop') not like '%sales2%', 'the main branch''s manager: not the other branch''s seller');
select pg_temp.expect_err(format('select public.chat_send(%L, %L, ''مرحبا'')', :'shop', :'m_sal2'), '42501');
select pg_temp.check(public.chat_send(:'shop', :'m_sal', 'مرحبا') is not null, 'his own seller');
select pg_temp.owner();
select pg_temp.check(pg_temp.people(:'shop') = :'owner_sees', 'the owner writes with everyone');
insert into public.branch_staff (id, shop_id, branch_id) values (:'m_mgr', :'shop', null);
select pg_temp.manager();
select pg_temp.check(pg_temp.people(:'shop') = :'before', 'a manager of every branch: all the staff');
select pg_temp.reset();
select pg_temp.check(public.server_version() = 189, 'version');
select 'ALL OK';
