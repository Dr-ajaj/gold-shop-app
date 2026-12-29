-- Scenario test for 20270209000000_v202_reset_and_delete_account.sql (run with supabase/tests/run.sh).
-- «تصفير كامل»: the owner is refused (even calling it directly), the developer
-- resets. «حذف الحساب»: staff and owners refused; the developer deletes a
-- seller (member row + sign-in account); an account in another shop stays;
-- the last owner, his own account and a hidden account are refused; a second
-- owner makes the first deletable. «أنشئ الحساب بكلمة السر»: the developer
-- makes a confirmed sign-in account for a member who never signed up; owners
-- refused; linked, existing, hidden and own e-mails refused.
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

-- ---------- «أنشئ الحساب بكلمة السر»: a member added by e-mail, never signed up ----------
set session_replication_role = replica;
insert into public.members (shop_id, email, role, active) values
  (:'shop', 'Fahad@AlJoud.demo', 'owner', true),
  (:'shop2', 'fahad@aljoud.demo', 'sales', true),
  (:'shop', 'pending@x.com', 'sales', true),
  (:'shop', 'hidden2@x.com', 'sales', true);
insert into auth.users (id, email, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000f1', 'pending@x.com', null);
insert into public.hidden_accounts (email) values ('hidden2@x.com') on conflict do nothing;
set session_replication_role = origin;
select id as m_new from public.members where shop_id = :'shop' and lower(email) = 'fahad@aljoud.demo' \gset
select id as m_new2 from public.members where shop_id = :'shop2' and email = 'fahad@aljoud.demo' \gset
select id as m_pend from public.members where shop_id = :'shop' and email = 'pending@x.com' \gset
select id as m_hid2 from public.members where shop_id = :'shop' and email = 'hidden2@x.com' \gset
select id as m_owner2 from public.members where shop_id = :'shop' and email = 'owner2@x.com' \gset
\set u_owner2 '00000000-0000-0000-0000-0000000000a2'

-- anyone but the developer is refused, even calling it directly
select pg_temp.as_user(:'u_owner2', gen_random_uuid());
select pg_temp.expect_err(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_new'), '42501');
select pg_temp.expect_err(format('select private.admin_create_member_account(%L, ''secret12'')', :'m_new'), '42501');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from auth.users where lower(email) = 'fahad@aljoud.demo'), 'no account made by the owner');

-- refusals
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.expect_err(format('select public.admin_create_member_account(%L, ''12345'')', :'m_new'), '22023');
select pg_temp.expect_err(format('select public.admin_create_member_account(%L, null)', :'m_new'), '22023');
select pg_temp.expect_hint(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_owner2'), 'linked');
select pg_temp.expect_hint(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_pend'), 'account_exists');
select pg_temp.expect_hint(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_hid2'), 'developer_account');
select pg_temp.expect_hint(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_dev'), 'own_account');
select pg_temp.expect_err(format('select public.admin_create_member_account(%L, ''secret12'')', gen_random_uuid()), 'P0002');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from auth.users where lower(email) = 'fahad@aljoud.demo'), 'nothing made by a refusal');

-- the developer makes it
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select public.admin_create_member_account(:'m_new', 'Joud-2026!') as r3 \gset
select pg_temp.reset();
select pg_temp.check((:'r3'::jsonb ->> 'ok')::boolean, 'ok true');
select pg_temp.check(position('Joud' in :'r3') = 0, 'the password is not returned');
select (:'r3'::jsonb ->> 'user_id') as u_new \gset
select pg_temp.check((select count(*) = 1 from auth.users where id = :'u_new' and email = 'fahad@aljoud.demo'
  and email_confirmed_at is not null and aud = 'authenticated' and role = 'authenticated'
  and instance_id = '00000000-0000-0000-0000-000000000000'
  and raw_app_meta_data ->> 'provider' = 'email' and (raw_user_meta_data ->> 'email_verified')::boolean
  and confirmation_token = '' and recovery_token = '' and email_change_token_new = '' and email_change = ''), 'confirmed account, GoTrue fields');
select pg_temp.check((select encrypted_password = extensions.crypt('Joud-2026!', encrypted_password) from auth.users where id = :'u_new'), 'the password signs in');
select pg_temp.check((select encrypted_password <> extensions.crypt('wrong', encrypted_password) from auth.users where id = :'u_new'), 'a wrong password does not');
select pg_temp.check((select encrypted_password like '$2%' from auth.users where id = :'u_new'), 'bcrypt hash');
select pg_temp.check((select count(*) = 1 from auth.identities where user_id = :'u_new' and provider = 'email'
  and provider_id = :'u_new' and identity_data ->> 'sub' = :'u_new' and identity_data ->> 'email' = 'fahad@aljoud.demo'
  and (identity_data ->> 'email_verified')::boolean and not (identity_data ->> 'phone_verified')::boolean), 'email identity');
select pg_temp.check((select user_id = :'u_new' from public.members where id = :'m_new'), 'member linked');
select pg_temp.check((select user_id = :'u_new' from public.members where id = :'m_new2'), 'his row in the other shop linked too');
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'account' and action = 'add' and entity_id = :'m_new'
  and details ->> 'email' = 'fahad@aljoud.demo' and (details ->> 'account_created')::boolean), 'account line');
select pg_temp.check((select count(*) = 0 from public.activity_log where details::text like '%Joud-2026%'), 'the password is never logged');
-- a second time: he has one now
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.expect_hint(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_new'), 'linked');
select pg_temp.expect_hint(format('select public.admin_create_member_account(%L, ''secret12'')', :'m_new2'), 'linked');
-- and from now on the usual «غيّر كلمة السر» works on it
select pg_temp.check((public.admin_set_password(:'u_new', 'other-pass') ->> 'confirmed')::boolean, 'admin_set_password works on it');
select pg_temp.reset();
select pg_temp.check((select encrypted_password = extensions.crypt('other-pass', encrypted_password) from auth.users where id = :'u_new'), 'new password set');
select pg_temp.check((select count(*) = 0 from private.staff_acts where fn = 'admin_create_member_account'), 'not a hub employee''s act');
select pg_temp.check(not has_function_privilege('anon', 'public.admin_create_member_account(uuid, text)', 'execute'), 'anon cannot call it');

select pg_temp.check(public.server_version() = 202, 'version');
select 'ALL OK';
