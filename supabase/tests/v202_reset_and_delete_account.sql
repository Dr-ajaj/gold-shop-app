-- Scenario test for 20270209000000_v202_reset_and_delete_account.sql (run with supabase/tests/run.sh).
-- «تصفير كامل»: the owner is refused (even calling it directly), the developer
-- resets. «حذف الحساب»: staff and owners refused; the developer deletes a
-- seller (member row + sign-in account); an account in another shop stays;
-- the last owner, his own account and a hidden account are refused; a second
-- owner makes the first deletable. «أنشئ الحساب بكلمة السر»: the developer
-- makes a confirmed sign-in account for a member who never signed up; owners
-- refused; linked, existing, hidden and own e-mails refused. «حذف» a device:
-- owners refused; from the plain list (record + approvals, sessions cleared)
-- and from the protected list (one approval; the record only with its last);
-- a blocked one goes with its block, its hardware twin stays blocked; his own
-- device in this session refused; it signs in again as a new one.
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

-- ---------- «حذف» a device (admin_delete_device) ----------
\set s_dev '00000000-0000-0000-0000-00000000dd01'
\set s_o2 '00000000-0000-0000-0000-00000000dd02'
set session_replication_role = replica;
insert into public.client_devices (device_id, user_id, email, platform, label, hardware_id, blocked, blocked_reason) values
  ('devPlainAAAAAAAAAAAA', :'u_owner2', 'owner2@x.com', 'android', 'Galaxy', null, false, null),
  ('devTwoShopsBBBBBBBBB', :'u_owner2', 'owner2@x.com', 'web', null, null, false, null),
  ('devBlockedCCCCCCCCCC', :'u_owner2', 'owner2@x.com', 'android', null, 'hwBLOCK123', true, 'سرقة'),
  ('devTwinDDDDDDDDDDDDD', :'u_owner2', 'owner2@x.com', 'android', null, 'hwBLOCK123', true, 'سرقة'),
  ('devMineEEEEEEEEEEEEE', :'u_dev', 'boss@x.com', 'web', null, null, false, null);
insert into public.client_sessions (session_id, user_id, build, platform, device_id) values
  (:'s_o2', :'u_owner2', 1, 'android', 'devPlainAAAAAAAAAAAA'),
  (:'s_dev', :'u_dev', 1, 'web', 'devMineEEEEEEEEEEEEE');
insert into public.device_approvals (shop_id, user_id, device_id, status) values
  (:'shop', :'u_owner2', 'devPlainAAAAAAAAAAAA', 'approved'),
  (:'shop', :'u_owner2', 'devTwoShopsBBBBBBBBB', 'approved'),
  (:'shop2', :'u_owner2', 'devTwoShopsBBBBBBBBB', 'approved'),
  (:'shop', :'u_owner2', 'devBlockedCCCCCCCCCC', 'blocked');
set session_replication_role = origin;
select id as a_two1 from public.device_approvals where shop_id = :'shop' and device_id = 'devTwoShopsBBBBBBBBB' \gset
select id as a_two2 from public.device_approvals where shop_id = :'shop2' and device_id = 'devTwoShopsBBBBBBBBB' \gset

-- anyone but the developer is refused
select pg_temp.as_user(:'u_owner2', gen_random_uuid());
select pg_temp.expect_err('select public.admin_delete_device(''devPlainAAAAAAAAAAAA'')', '42501');
select pg_temp.expect_err('select private.admin_delete_device(''devPlainAAAAAAAAAAAA'', null)', '42501');
select pg_temp.reset();
select pg_temp.check(not has_function_privilege('anon', 'public.admin_delete_device(text, uuid)', 'execute'), 'anon cannot delete a device');

-- refusals
select pg_temp.as_user(:'u_dev', :'s_dev');
select pg_temp.expect_err('select public.admin_delete_device()', '22023');
select pg_temp.expect_err(format('select public.admin_delete_device(''devPlainAAAAAAAAAAAA'', %L)', :'a_two1'), '22023');
select pg_temp.expect_err('select public.admin_delete_device(''devNoSuchFFFFFFFFFFF'')', 'P0002');
select pg_temp.expect_err(format('select public.admin_delete_device(null, %L)', gen_random_uuid()), 'P0002');
select pg_temp.expect_hint('select public.admin_delete_device(''devMineEEEEEEEEEEEEE'')', 'own_device');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from public.client_devices where device_id = 'devMineEEEEEEEEEEEEE'), 'his own device stays');

-- from the plain list: record, approvals and the session's link go
select pg_temp.as_user(:'u_dev', :'s_dev');
select public.admin_delete_device('devPlainAAAAAAAAAAAA') as d1 \gset
select pg_temp.reset();
select pg_temp.check((:'d1'::jsonb ->> 'device_deleted')::boolean and (:'d1'::jsonb ->> 'approvals')::int = 1
  and not (:'d1'::jsonb ->> 'was_blocked')::boolean, 'plain delete result');
select pg_temp.check((select count(*) = 0 from public.client_devices where device_id = 'devPlainAAAAAAAAAAAA'), 'device record gone');
select pg_temp.check((select count(*) = 0 from public.device_approvals where device_id = 'devPlainAAAAAAAAAAAA'), 'its approval gone');
select pg_temp.check((select device_id is null from public.client_sessions where session_id = :'s_o2'), 'session names no device now');
select pg_temp.check((select count(*) = 1 from public.client_sessions where session_id = :'s_o2'), 'nobody signed out');
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'device' and action = 'delete' and shop_id = :'shop'
  and details ->> 'label' = 'Galaxy' and details ->> 'email' = 'owner2@x.com'), 'a line in his shop');

-- it signs in again: a new device
select pg_temp.as_user(:'u_owner2', :'s_o2');
select public.register_device('devPlainAAAAAAAAAAAA', 'android', 'Galaxy', 1, null);
select pg_temp.reset();
select pg_temp.check((select not blocked from public.client_devices where device_id = 'devPlainAAAAAAAAAAAA'), 'back as a new device');

-- from the protected list: one approval; the record stays while another shop has one
select pg_temp.as_user(:'u_dev', :'s_dev');
select public.admin_delete_device(null, :'a_two1') as d2 \gset
select pg_temp.reset();
select pg_temp.check(not (:'d2'::jsonb ->> 'device_deleted')::boolean, 'record kept for the other shop');
select pg_temp.check((select count(*) = 1 from public.device_approvals where device_id = 'devTwoShopsBBBBBBBBB' and id = :'a_two2'), 'other shop''s approval stays');
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'device' and entity_id = :'a_two1' and shop_id = :'shop'), 'one line, this shop');
select pg_temp.as_user(:'u_dev', :'s_dev');
select pg_temp.check((public.admin_delete_device(null, :'a_two2') ->> 'device_deleted')::boolean, 'last approval takes the record');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from public.client_devices where device_id = 'devTwoShopsBBBBBBBBB'), 'record gone with its last approval');

-- a blocked device goes with its block; its hardware twin stays blocked
select pg_temp.as_user(:'u_dev', :'s_dev');
select public.admin_delete_device('devBlockedCCCCCCCCCC') as d3 \gset
select pg_temp.reset();
select pg_temp.check((:'d3'::jsonb ->> 'was_blocked')::boolean, 'reported as blocked');
select pg_temp.check((select count(*) = 0 from public.client_devices where device_id = 'devBlockedCCCCCCCCCC'), 'blocked record gone');
select pg_temp.check((select blocked from public.client_devices where device_id = 'devTwinDDDDDDDDDDDDD'), 'twin still blocked');
select pg_temp.as_user(:'u_owner2', gen_random_uuid());
select public.register_device('devBlockedCCCCCCCCCC', 'android', null, 1, 'hwBLOCK123');
select pg_temp.reset();
select pg_temp.check((select blocked from public.client_devices where device_id = 'devBlockedCCCCCCCCCC'), 'same phone comes back blocked');
select pg_temp.check((select count(*) = 0 from private.staff_acts where fn = 'admin_delete_device'), 'device delete not a hub employee''s act');

select pg_temp.check(public.server_version() = 202, 'version');
-- ---------- «اطلب الموافقة من الدعم» (device_help_*) ----------
\set u_help '00000000-0000-0000-0000-0000000000f9'
\set s_help '00000000-0000-0000-0000-00000000ff01'
insert into auth.users (id, email, email_confirmed_at) values (:'u_help', 'helper@x.com', now());
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values (:'shop', 'helper@x.com', 'sales', :'u_help', true);
set session_replication_role = origin;
insert into public.shop_device_rules (shop_id, enabled) values (:'shop', true)
  on conflict (shop_id) do update set enabled = true;
-- the device signs in: waiting for approval
select pg_temp.as_user(:'u_help', :'s_help');
select public.register_device('devHelpGGGGGGGGGGGGG', 'web', 'Chrome', 1, null);
select pg_temp.check(private.device_state(:'shop') = 'pending', 'helper: device waits');
select pg_temp.check((public.device_help_state() ->> 'left_today')::int = 3 and (public.device_help_state() ->> 'wait_seconds')::int = 0, 'nothing sent yet');
select public.device_help_request('  أنا الموظف الجديد،   جهاز المحل  ') as h1 \gset
select pg_temp.check((:'h1'::jsonb ->> 'sent')::int = 1 and (:'h1'::jsonb ->> 'left_today')::int = 2, 'sent once, two left');
select pg_temp.check((:'h1'::jsonb ->> 'wait_seconds')::int between 290 and 300, 'next one in 5 minutes');
select pg_temp.expect_hint('select public.device_help_request()', 'wait');
select pg_temp.expect_err('select public.device_help_request()', '54000');
select pg_temp.expect_err('select public.admin_device_requests()', '42501');
select pg_temp.reset();
select pg_temp.check((select note = 'أنا الموظف الجديد، جهاز المحل' and email = 'helper@x.com' and label = 'Chrome' and status = 'open'
  from public.device_help_requests where user_id = :'u_help'), 'note trimmed, e-mail and device kept');
select pg_temp.check((select count(*) = 1 from public.device_help_requests where user_id = :'u_help'), 'one row');
-- a long note is cut to 80
update public.device_help_requests set created_at = created_at - interval '6 minutes' where user_id = :'u_help';
select pg_temp.as_user(:'u_help', :'s_help');
select public.device_help_request(repeat('ب', 200)) as h2 \gset
select pg_temp.check((:'h2'::jsonb ->> 'left_today')::int = 1, 'second send, one left');
select pg_temp.reset();
select pg_temp.check((select length(note) = 80 from public.device_help_requests where user_id = :'u_help' order by created_at desc limit 1), 'note cut to 80');
update public.device_help_requests set created_at = created_at - interval '6 minutes' where user_id = :'u_help';
select pg_temp.as_user(:'u_help', :'s_help');
select public.device_help_request(null) as h3 \gset
select pg_temp.check((:'h3'::jsonb ->> 'left_today')::int = 0, 'third send, none left');
select pg_temp.reset();
update public.device_help_requests set created_at = created_at - interval '6 minutes' where user_id = :'u_help';
select pg_temp.as_user(:'u_help', :'s_help');
select pg_temp.expect_hint('select public.device_help_request()', 'too_many');
select pg_temp.check((public.device_help_state() ->> 'wait_seconds')::int > 3600, 'next after the day''s window');
-- a session without a device, and someone whose device is not waiting
select pg_temp.as_user(:'u_help', gen_random_uuid());
select pg_temp.check(not (public.device_help_state() ->> 'device')::boolean, 'no device in this session');
select pg_temp.expect_hint('select public.device_help_request()', 'no_device');
select pg_temp.reset();
insert into public.client_devices (device_id, user_id, email, platform) values ('devOkHHHHHHHHHHHHHHH', :'u_owner2', 'owner2@x.com', 'web');
insert into public.client_sessions (session_id, user_id, build, platform, device_id) values ('00000000-0000-0000-0000-00000000ff02', :'u_owner2', 1, 'web', 'devOkHHHHHHHHHHHHHHH');
select pg_temp.as_user(:'u_owner2', '00000000-0000-0000-0000-00000000ff02');
select pg_temp.expect_hint('select public.device_help_request()', 'not_pending');
select pg_temp.reset();
select pg_temp.check(not has_function_privilege('anon', 'public.device_help_request(text)', 'execute'), 'anon cannot send');
select pg_temp.check(not has_function_privilege('anon', 'public.admin_device_requests()', 'execute'), 'anon cannot list');
select pg_temp.check((select keys = '{devices.decide}' from private.staff_acts where fn = 'admin_device_requests'), 'hub employees: devices.decide');

-- the developer sees one line per waiting device (the newest send), approves it
select pg_temp.as_user(:'u_dev', :'s_dev');
select public.admin_device_requests() as list \gset
select pg_temp.check(jsonb_array_length(:'list'::jsonb) = 1, 'one line for the device');
select pg_temp.check((:'list'::jsonb -> 0 ->> 'times')::int = 3 and :'list'::jsonb -> 0 ->> 'shop_name' is not null
  and :'list'::jsonb -> 0 ->> 'role' = 'sales' and :'list'::jsonb -> 0 ->> 'note' is null, 'newest send, three today, shop and role');
select (:'list'::jsonb -> 0 ->> 'approval_id') as help_approval \gset
select public.admin_decide_device(:'help_approval', true) is not null;
select pg_temp.check(jsonb_array_length(public.admin_device_requests()) = 0, 'gone from the list once approved');
select pg_temp.reset();
select pg_temp.check((select bool_and(status = 'approved' and decided_at is not null) from public.device_help_requests where user_id = :'u_help'), 'requests closed as approved');
select pg_temp.as_user(:'u_help', :'s_help');
select pg_temp.check(private.device_state(:'shop') = 'ok', 'the device is in («تحديث» works)');
select pg_temp.check(public.device_help_state() ->> 'status' = 'approved', 'the screen can tell');
select pg_temp.reset();
-- rings carry what to open
select pg_temp.check(position('''open''' in pg_get_functiondef('private.support_chat_push()'::regprocedure)) > 0
  and position('تم قبول طلبك، تفضل إلى المحادثة' in pg_get_functiondef('private.support_chat_push()'::regprocedure)) > 0, 'accept ring says what to open');
select pg_temp.check(position('''member''' in pg_get_functiondef('private.support_push()'::regprocedure)) > 0, 'message ring names the conversation');
select pg_temp.check(exists (select 1 from pg_trigger where tgname = 'device_help_push'), 'device request rings');

select 'ALL OK';
