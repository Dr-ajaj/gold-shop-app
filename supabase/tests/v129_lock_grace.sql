-- Scenario test for 20261202200000_v129_lock_grace.sql (run with supabase/tests/run.sh).
-- Developer-only «مهلة»: owners cannot set or see it in the license; while it runs,
-- writes from an older build pass the GS426 guard and access_status carries it.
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

-- developer raises min_build to 13
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select public.admin_set_min_build(13);
select pg_temp.reset();

-- owner on build 12: refused (GS426); cannot set or see the grace
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
select public.register_client(12, 'android');
select pg_temp.expect_err($q$insert into public.customers (shop_id, name) values ('$q$ || :'shop' || $q$', 'X')$q$, 'GS426');
select pg_temp.expect_err($q$select public.admin_set_lock_grace('$q$ || :'shop' || $q$', now() + interval '3 days')$q$, '42501');
select pg_temp.expect_err($q$update public.shops set lock_grace_until = now() + interval '3 days' where id = '$q$ || :'shop' || $q$'$q$, '42501');
select pg_temp.check(public.access_status() ->> 'lock_grace_until' is null, 'no grace yet');
select pg_temp.reset();

-- developer grants 3 days
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_set_lock_grace(:'shop', now() + interval '3 days') ->> 'lock_grace_until') is not null, 'developer sees the grace');
select pg_temp.check((select (x ->> 'lock_grace_until') is not null from jsonb_array_elements(public.admin_shops()) x limit 1), 'admin_shops lists it');
select pg_temp.reset();

-- owner on build 12 may write now; access_status carries the date, the license json does not
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
insert into public.customers (shop_id, name) values (:'shop', 'during grace');
select pg_temp.check(public.access_status() ->> 'lock_grace_until' is not null, 'app receives the grace');
select pg_temp.check(public.access_status() -> 'license' ->> 'lock_grace_until' is null, 'license json hides it from the owner');
select pg_temp.reset();

-- developer cancels (null) → GS426 again; a past date also counts as none
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_set_lock_grace(:'shop', null) ->> 'lock_grace_until') is null, 'cancelled');
select pg_temp.check((public.admin_set_lock_grace(:'shop', now() - interval '1 day') ->> 'lock_grace_until') is null, 'past = none');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','20000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($q$insert into public.customers (shop_id, name) values ('$q$ || :'shop' || $q$', 'Z')$q$, 'GS426');
select pg_temp.reset();
select 'ALL OK';
