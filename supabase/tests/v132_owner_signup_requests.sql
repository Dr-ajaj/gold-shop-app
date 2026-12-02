-- Scenario test for 20261202600000_v132_owner_signup_requests.sql (run with supabase/tests/run.sh).
-- Confirmed sign-ups without a shop show up in the owner's «طلبات الانضمام»
-- (source 'signup'); approve / reject work without a code; unconfirmed
-- accounts and the developer are never listed; another shop's owner can't
-- read this shop's list; code requests keep working (source 'code').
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

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dr.mohammedajaj@gmail.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000a2','owner2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b1','sign1@x.com', now() - interval '1 day'),
 ('00000000-0000-0000-0000-0000000000b2','sign2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b3','coder@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b4','devrej@x.com', now());
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000e1','unconfirmed@x.com');
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
-- a second shop with its own owner (test only; real projects have one shop)
insert into public.shops (name_ar, customer_no) values ('محل تاني', 2) returning id as shop2 \gset
set session_replication_role = replica; -- skip the member guard triggers for this fixture
insert into public.members (shop_id, email, role) values (:'shop2', 'owner2@x.com', 'owner');
set session_replication_role = origin;

-- developer rejects devrej → never listed for the owner
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select public.admin_reject_user('00000000-0000-0000-0000-0000000000b4');
select pg_temp.reset();

-- coder redeems an invite → 'code' item
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.owner_create_invite(:'shop', 'QWE234');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b3','10000000-0000-0000-0000-0000000000b3');
select public.redeem_invite('QWE234');
select pg_temp.reset();

-- owner's list
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.owner_join_requests(:'shop') as list \gset
select pg_temp.check(jsonb_array_length(:'list'::jsonb) = 3, 'three items (2 signups + 1 code)');
select pg_temp.check(exists (select 1 from jsonb_array_elements(:'list'::jsonb) e
  where e->>'email' = 'sign1@x.com' and e->>'source' = 'signup' and e ? 'requested_at' and e ? 'user_id'), 'signup user listed');
select pg_temp.check(exists (select 1 from jsonb_array_elements(:'list'::jsonb) e
  where e->>'email' = 'coder@x.com' and e->>'source' = 'code'), 'code request listed as code');
select pg_temp.check(not exists (select 1 from jsonb_array_elements(:'list'::jsonb) e
  where e->>'email' in ('unconfirmed@x.com', 'dr.mohammedajaj@gmail.com', 'owner@x.com', 'owner2@x.com', 'devrej@x.com')),
  'unconfirmed / developer / members / developer-rejected not listed');
select pg_temp.check((:'list'::jsonb -> 0 ->> 'requested_at')::timestamptz >= (:'list'::jsonb -> 2 ->> 'requested_at')::timestamptz, 'newest first');
-- approve / reject refuse accounts that are not candidates
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000e1', 'sales')$q$, 'P0002');
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000d1', 'sales')$q$, 'P0002');
select pg_temp.expect_err($q$select public.owner_reject_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b4')$q$, 'P0002');
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000a2', 'sales')$q$, 'P0002');
-- never owner
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b1', 'owner')$q$, '42501');
-- approve a signup
select pg_temp.check(public.owner_approve_request(:'shop', '00000000-0000-0000-0000-0000000000b1', 'sales', '2027-01-31') ->> 'role' = 'sales', 'signup approved as sales');
-- reject a signup → hidden
select public.owner_reject_request(:'shop', '00000000-0000-0000-0000-0000000000b2');
select public.owner_join_requests(:'shop') as list2 \gset
select pg_temp.check(jsonb_array_length(:'list2'::jsonb) = 1 and :'list2'::jsonb -> 0 ->> 'email' = 'coder@x.com', 'only the code request left');
select pg_temp.expect_err($q$select public.owner_reject_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b2')$q$, 'P0002');
-- code request still approves as before
select pg_temp.check(public.owner_approve_request(:'shop', '00000000-0000-0000-0000-0000000000b3', 'viewer') ->> 'role' = 'viewer', 'code request approved');
select pg_temp.check(jsonb_array_length(public.owner_join_requests(:'shop')) = 0, 'list empty');
select pg_temp.reset();

-- the approved signup is a member; the rejected one sees the rejection
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select pg_temp.check(public.access_status() -> 'member' ->> 'access_until' = '2027-01-31', 'signup now member with access date');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2','10000000-0000-0000-0000-0000000000b2');
select pg_temp.check((public.access_status() -> 'join_request' ->> 'rejected')::boolean, 'rejected signup sees rejection');
select pg_temp.check(public.access_status() -> 'member' = 'null'::jsonb, 'rejected signup has no membership');
-- a non-owner cannot read or act
select pg_temp.expect_err($q$select public.owner_join_requests('$q$ || :'shop' || $q$')$q$, '42501');
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b2', 'sales')$q$, '42501');
select pg_temp.reset();

-- developer list keeps its own behaviour: rejected-by-owner sign2 is still there
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(exists (select 1 from jsonb_array_elements(public.admin_pending_users()) e where e->>'email' = 'sign2@x.com'), 'developer still sees sign2');
select pg_temp.reset();

-- owner of another shop can't see / act on this shop
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000b5','late@x.com', now());
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2','10000000-0000-0000-0000-0000000000a2');
select pg_temp.expect_err($q$select public.owner_join_requests('$q$ || :'shop' || $q$')$q$, '42501');
select pg_temp.expect_err($q$select public.owner_reject_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b5')$q$, '42501');
select pg_temp.expect_err($q$select public.owner_approve_request('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b5', 'sales')$q$, '42501');
select pg_temp.reset();
-- the helper is not callable by app users
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($q$select private.signup_candidate_email('$q$ || :'shop' || $q$', '00000000-0000-0000-0000-0000000000b5')$q$, '42501');
select pg_temp.reset();
select 'ALL OK';
