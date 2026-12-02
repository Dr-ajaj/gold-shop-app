-- Scenario test for 20261202300000_v130_seasonal_theme.sql (run with supabase/tests/run.sh).
-- Developer-only seasonal theme: owners cannot set it (RPC or direct update);
-- access_status carries it to the shop's apps; the license json hides it
-- from owners; unknown themes are refused; null ends it.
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
  if not coalesce(p_ok, false) then raise exception 'FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dr.mohammedajaj@gmail.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
select id as shop from public.shops \gset

-- owner: no theme yet; cannot set it via the RPC or directly
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.access_status() ->> 'active_theme' is null, 'no theme yet');
select pg_temp.expect_err($q$select public.admin_set_theme('$q$ || :'shop' || $q$', 'winter')$q$, '42501');
select pg_temp.expect_err($q$update public.shops set active_theme = 'winter' where id = '$q$ || :'shop' || $q$'$q$, '42501');
select pg_temp.reset();

-- developer turns on winter; unknown themes refused
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_theme(:'shop', 'winter') ->> 'active_theme' = 'winter', 'developer sets winter');
select pg_temp.expect_err($q$select public.admin_set_theme('$q$ || :'shop' || $q$', 'summer')$q$, '22023');
select pg_temp.check((select (x ->> 'active_theme') = 'winter' from jsonb_array_elements(public.admin_shops()) x limit 1), 'admin_shops lists it');
select pg_temp.check(public.access_status() ->> 'active_theme' = 'winter', 'developer (not a member) sees the shop theme');
select pg_temp.reset();

-- owner's app receives it; the license json does not show it; other fields intact
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.access_status() ->> 'active_theme' = 'winter', 'app receives the theme');
select pg_temp.check(public.access_status() -> 'license' ->> 'active_theme' is null, 'license json hides it from the owner');
select pg_temp.check(public.access_status() ?& array['developer','member','blocked','blocked_reason','license','today','lock_grace_until','join_request','rejected'], 'older fields kept');
select pg_temp.reset();

-- developer ends it ('' and null both mean none)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_theme(:'shop', '') ->> 'active_theme' is null, 'ended with empty');
select public.admin_set_theme(:'shop', 'winter');
select pg_temp.check(public.admin_set_theme(:'shop', null) ->> 'active_theme' is null, 'ended with null');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.access_status() ->> 'active_theme' is null, 'app sees the end');
select pg_temp.reset();
select 'ALL OK';
