-- Scenario test for 20261202000000_v100_invites_min_build.sql (run with supabase/tests/run.sh).
-- Owner invite → join request → owner approval; developer-only RPCs refuse others;
-- min_build gate refuses writes from old/unregistered sessions, not server contexts.
\set ON_ERROR_STOP 1
-- helpers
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

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dr.mohammedajaj@gmail.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b1','new@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b2','new2@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select email, role, user_id is not null as linked from public.members;
select id as shop from public.shops \gset

-- owner
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.register_client(12, 'android');
select public.owner_create_invite(:'shop', 'abc234');
select pg_temp.expect_err('select public.admin_pending_users()', '42501');
select pg_temp.expect_err('select public.admin_set_min_build(5)', '42501');
select pg_temp.expect_err('select public.admin_shops()', '42501');
select (public.access_status() -> 'license' ->> 'note') is null as owner_cannot_see_note;
select pg_temp.reset();

-- new user: no access
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select public.access_status() - 'today' as new_status;
select pg_temp.expect_err($q$select public.owner_create_invite('$q$ || :'shop' || $q$', 'ZZZ999')$q$, '42501');
select pg_temp.expect_err($q$select public.owner_join_requests('$q$ || :'shop' || $q$')$q$, '42501');
select public.redeem_invite('abc234');
select public.access_status() -> 'join_request' ->> 'shop_name' as requested_shop;
select pg_temp.reset();

-- developer sees new2 (no request) and new (with request) in pending
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select jsonb_array_length(public.admin_pending_users()) as dev_pending;
select pg_temp.reset();

-- new2 cannot reuse the one-time code
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2','10000000-0000-0000-0000-0000000000b2');
select pg_temp.expect_err($$select public.redeem_invite('ABC234')$$, 'P0002');
select pg_temp.reset();

-- owner approves new
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.owner_join_requests(:'shop');
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b1', 'owner')$q$, '42501');
select public.owner_approve_request(:'shop', '00000000-0000-0000-0000-0000000000b1', 'sales') ->> 'role' as approved_role;
select jsonb_array_length(public.owner_join_requests(:'shop')) as open_after;
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select public.access_status() -> 'member' ->> 'role' as new_role_now;
select pg_temp.reset();

-- developer rejects new2 -> new2 sees rejected
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select public.admin_reject_user('00000000-0000-0000-0000-0000000000b2');
select public.admin_set_min_build(12);
select public.admin_app_config();
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2','10000000-0000-0000-0000-0000000000b2');
select public.access_status() ->> 'rejected' as new2_rejected;
select pg_temp.reset();

-- min build: owner session registered with 11 cannot write; 12 can; unregistered cannot
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
select public.register_client(11, 'ios');
select pg_temp.expect_err($q$insert into public.customers (shop_id, name) values ('$q$ || :'shop' || $q$', 'X')$q$, 'GS426');
select count(*) >= 0 as reads_still_work from public.customers;
select public.register_client(12, 'ios');
insert into public.customers (shop_id, name) values (:'shop', 'Y');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','30000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($q$insert into public.expenses (shop_id, category, amount_usd) values ('$q$ || :'shop' || $q$', 'x', 1)$q$, 'GS426');
select pg_temp.reset();

-- server context (no JWT): e-mail confirmation still links an invited member
insert into public.members (shop_id, email, role) values (:'shop', 'late@x.com', 'viewer');
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000c1', 'late@x.com');
update auth.users set email_confirmed_at = now() where email = 'late@x.com';
select email, user_id is not null as linked from public.members where email = 'late@x.com';
select 'ALL OK';
