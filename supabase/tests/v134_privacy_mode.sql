-- Scenario test for 20261202800000_v134_privacy_mode.sql (run with supabase/tests/run.sh).
-- «وضع الخصوصية»: support_numbers_visible starts false; only the shop's owner
-- changes it (RPC or direct update); the developer is refused — even holding an
-- owner row — and so are managers; access_status carries it to the shop's apps
-- and to the developer (member or not); older access_status fields are kept.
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
 ('00000000-0000-0000-0000-0000000000b1','manager@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
set session_replication_role = replica; -- fixture rows without the member guards
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'manager@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true);
set session_replication_role = origin;

select pg_temp.check((select support_numbers_visible = false from public.shops where id = :'shop'), 'starts hidden');

-- developer (not a member): sees the shop's value, cannot change it
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.access_status() ->> 'support_numbers_visible' = 'false', 'developer sees hidden');
select pg_temp.expect_err($q$select public.owner_set_support_access('$q$ || :'shop' || $q$', true)$q$, '42501');
select pg_temp.reset();

-- manager: RPC refused; a direct update changes nothing (RLS) / is refused
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select pg_temp.check(public.access_status() ->> 'support_numbers_visible' = 'false', 'manager app gets the value');
select pg_temp.expect_err($q$select public.owner_set_support_access('$q$ || :'shop' || $q$', true)$q$, '42501');
update public.shops set support_numbers_visible = true where id = :'shop';
select pg_temp.reset();
select pg_temp.check((select support_numbers_visible = false from public.shops where id = :'shop'), 'manager changed nothing');

-- owner: on, off, on — by RPC and by a direct update of his shop row
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.owner_set_support_access(:'shop', true) = true, 'owner allows');
select pg_temp.check(public.access_status() ->> 'support_numbers_visible' = 'true', 'owner app gets true');
select pg_temp.check(public.owner_set_support_access(:'shop', false) = false, 'owner stops it');
update public.shops set support_numbers_visible = true where id = :'shop';
select pg_temp.expect_err($q$select public.owner_set_support_access('$q$ || :'shop' || $q$', null)$q$, '22023');
select pg_temp.check(public.access_status() ?& array['developer','member','blocked','blocked_reason','license','today','lock_grace_until','active_theme','join_request','rejected','support_numbers_visible'], 'older fields kept');
select pg_temp.reset();
select pg_temp.check((select support_numbers_visible = true from public.shops where id = :'shop'), 'owner direct update stored');
select pg_temp.check(exists (select 1 from public.client_presence where user_id = '00000000-0000-0000-0000-0000000000a1'), 'presence still recorded');

-- developer (not a member) now sees true for the shop he views
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.access_status() ->> 'support_numbers_visible' = 'true', 'developer sees allowed');
select pg_temp.reset();

-- developer holding an OWNER row of the shop: still refused (RPC and direct)
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'dr.mohammedajaj@gmail.com', 'owner', '00000000-0000-0000-0000-0000000000d1', true);
set session_replication_role = origin;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.access_status() ->> 'support_numbers_visible' = 'true', 'developer member gets his shop value');
select pg_temp.expect_err($q$select public.owner_set_support_access('$q$ || :'shop' || $q$', false)$q$, '42501');
select pg_temp.expect_err($q$update public.shops set support_numbers_visible = false where id = '$q$ || :'shop' || $q$'$q$, '42501');
-- other columns of the row stay editable for an owner (only this one is guarded)
update public.shops set name_ar = name_ar where id = :'shop';
select pg_temp.reset();
select pg_temp.check((select support_numbers_visible = true from public.shops where id = :'shop'), 'developer changed nothing');

-- a caller without a JWT cannot flip it either; a new shop starts hidden
select pg_temp.expect_err($q$update public.shops set support_numbers_visible = false where id = '$q$ || :'shop' || $q$'$q$, '42501');
insert into public.shops (name_ar, customer_no, support_numbers_visible) values ('محل تاني', 2, true) returning id as shop2 \gset
select pg_temp.check((select support_numbers_visible = false from public.shops where id = :'shop2'), 'new shop starts hidden');

-- anon cannot call the RPC
set role anon;
select pg_temp.expect_err($q$select public.owner_set_support_access('$q$ || :'shop' || $q$', false)$q$, '42501');
select pg_temp.reset();
select 'ALL OK';
