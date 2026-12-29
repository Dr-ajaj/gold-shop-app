-- Scenario test for 20270209000000_v202_reset_and_delete_account.sql (run with supabase/tests/run.sh).
-- «تصفير كامل»: the owner is refused (even calling it directly), the developer
-- resets. «حذف الحساب»: staff and owners refused; the developer deletes a
-- seller (member row + sign-in account); an account in another shop stays;
-- the last owner, his own account and a hidden account are refused; a second
-- owner makes the first deletable.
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
-- The hint the hub shows in Arabic.
create or replace function pg_temp.expect_hint(p_sql text, p_hint text) returns text language plpgsql as $$
declare h text;
begin
  execute p_sql;
  raise exception 'EXPECTED HINT % but succeeded: %', p_hint, p_sql;
exception when others then
  get stacked diagnostics h = pg_exception_hint;
  if h is distinct from p_hint then raise exception 'EXPECTED hint % got % (%) for %', p_hint, h, sqlerrm, p_sql; end if;
  return 'ok CHECK hint ' || p_hint;
end $$;
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;

\ir ../migrations/20270209000000_v202_reset_and_delete_account.sql
\ir ../migrations/20270209000000_v202_reset_and_delete_account.sql
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','boss@x.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000a2','owner2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c2','both@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e1','hidden@x.com', now());
insert into public.developers (email) values ('boss@x.com') on conflict do nothing;
insert into public.hidden_accounts (email) values ('hidden@x.com') on conflict do nothing;
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
insert into public.shops (name_ar, customer_no) values ('محل تاني', 202) returning id as shop2 \gset
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'both@x.com', 'sales', '00000000-0000-0000-0000-0000000000c2', true),
  (:'shop2', 'both@x.com', 'manager', '00000000-0000-0000-0000-0000000000c2', true),
  (:'shop', 'hidden@x.com', 'owner', '00000000-0000-0000-0000-0000000000e1', true),
  (:'shop', 'boss@x.com', 'owner', '00000000-0000-0000-0000-0000000000d1', true);
insert into public.customers (shop_id, name) values (:'shop', 'زبون');
-- The hidden owner and the developer's own row count as owners on the server;
-- for the last-owner case they are inactive.
update public.members set active = false where shop_id = :'shop' and email in ('hidden@x.com', 'boss@x.com');
set session_replication_role = origin;
select id as m_owner from public.members where shop_id = :'shop' and email = 'owner@x.com' \gset
select id as m_sales from public.members where shop_id = :'shop' and email = 'sales@x.com' \gset
select id as m_both from public.members where shop_id = :'shop' and email = 'both@x.com' \gset
select id as m_hidden from public.members where shop_id = :'shop' and email = 'hidden@x.com' \gset
select id as m_dev from public.members where shop_id = :'shop' and email = 'boss@x.com' \gset
\set u_owner '00000000-0000-0000-0000-0000000000a1'
\set u_sales '00000000-0000-0000-0000-0000000000c1'
\set u_dev '00000000-0000-0000-0000-0000000000d1'

-- ---------- «تصفير كامل»: the developer only ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err(format('select public.storage_reset(%L, ''RESET'')', :'shop'), '42501');
select pg_temp.expect_err(format('select private.storage_reset(%L, ''RESET'')', :'shop'), '42501');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from public.customers where shop_id = :'shop'), 'nothing reset by the owner');
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.expect_err(format('select public.storage_reset(%L, ''RESET'')', :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.expect_err(format('select public.storage_reset(%L, ''reset'')', :'shop'), '22023');
select pg_temp.check((public.storage_reset(:'shop', 'RESET') ->> 'total')::int > 0, 'the developer resets');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from public.customers where shop_id = :'shop'), 'customers gone');
select pg_temp.check((select count(*) = 1 from public.activity_log where shop_id = :'shop' and entity = 'storage_reset'), 'one log line');
select pg_temp.check((select count(*) = 5 from public.members where shop_id = :'shop'), 'staff stay');
select pg_temp.check((select count(*) = 0 from private.staff_acts where fn in ('storage_reset', 'admin_delete_member_account')), 'not a hub employee''s act');

-- ---------- «حذف الحساب»: refused to anyone but the developer ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err(format('select public.admin_delete_member_account(%L)', :'m_sales'), '42501');
select pg_temp.reset();
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.expect_err(format('select public.admin_delete_member_account(%L)', :'m_sales'), '42501');
select pg_temp.reset();

-- ---------- the developer deletes a seller: row and account ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select public.admin_delete_member_account(:'m_sales') as r1 \gset
select pg_temp.check((:'r1'::jsonb ->> 'account_deleted')::boolean, 'account deleted');
select pg_temp.check(not (:'r1'::jsonb ->> 'other_shops')::boolean, 'in no other shop');
select pg_temp.expect_err(format('select public.admin_delete_member_account(%L)', :'m_sales'), 'P0002');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from public.members where id = :'m_sales'), 'member row gone');
select pg_temp.check((select count(*) = 0 from auth.users where id = :'u_sales'), 'sign-in account gone');
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'members' and action = 'delete' and entity_id = :'m_sales'), 'members_log line');
select pg_temp.check((select details ->> 'email' = 'sales@x.com' from public.activity_log where entity = 'account' and entity_id = :'m_sales'), 'account line');

-- ---------- an account in another shop stays ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select public.admin_delete_member_account(:'m_both') as r2 \gset
select pg_temp.reset();
select pg_temp.check(not (:'r2'::jsonb ->> 'account_deleted')::boolean and (:'r2'::jsonb ->> 'other_shops')::boolean, 'kept for the other shop');
select pg_temp.check((select count(*) = 1 from auth.users where email = 'both@x.com'), 'account still there');
select pg_temp.check((select count(*) = 1 from public.members where email = 'both@x.com'), 'only the other shop''s row');

-- ---------- refusals ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.expect_hint(format('select public.admin_delete_member_account(%L)', :'m_owner'), 'last_owner');
select pg_temp.expect_hint(format('select public.admin_delete_member_account(%L)', :'m_dev'), 'own_account');
select pg_temp.expect_hint(format('select public.admin_delete_member_account(%L)', :'m_hidden'), 'developer_account');
select pg_temp.expect_err(format('select public.admin_delete_member_account(%L)', gen_random_uuid()), 'P0002');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from public.members where id = :'m_owner'), 'the owner stays');

-- ---------- a second owner: the first can go ----------
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active)
  values (:'shop', 'owner2@x.com', 'owner', '00000000-0000-0000-0000-0000000000a2', true);
set session_replication_role = origin;
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check((public.admin_delete_member_account(:'m_owner') ->> 'account_deleted')::boolean, 'first owner deleted');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from auth.users where id = :'u_owner'), 'owner''s account gone');
select pg_temp.check((select count(*) = 1 from public.members where shop_id = :'shop' and role = 'owner' and active), 'one owner left');

select pg_temp.check(public.server_version() = 202, 'version');
select 'ALL OK';
