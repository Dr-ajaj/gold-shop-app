-- Scenario test for 20261230000000_v161_developer_second_code.sql (run with supabase/tests/run.sh).
\set ON_ERROR_STOP 1
-- created by a migration the local server may skip (needs the http extension)
create table if not exists public.price_fetch_log (shop_id uuid, at timestamptz);
create schema if not exists cron;
create table if not exists cron.job_run_details (end_time timestamptz);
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
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active)
  values (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now());
insert into public.developers (email) values ('dev@example.com') on conflict do nothing;
create or replace function pg_temp.as_dev(p_aal text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000d1',
    'session_id', '10000000-0000-0000-0000-0000000000d1', 'role', 'authenticated', 'aal', p_aal)::text, false);
  perform set_config('role', 'authenticated', false);
end $$;

-- no code turned on: as before (also a token without the claim, or a code never finished)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(private.is_developer(), 'no code: developer');
select pg_temp.reset();
insert into auth.mfa_factors (user_id, status) values ('00000000-0000-0000-0000-0000000000d1', 'unverified');
select pg_temp.as_dev('aal1');
select pg_temp.check(private.is_developer(), 'unfinished code: developer');
select pg_temp.reset();
update auth.mfa_factors set status = 'verified';

-- turned on: the password alone gives nothing
select pg_temp.as_dev('aal1');
select pg_temp.check(not private.is_developer(), 'password only: not developer');
select pg_temp.check((public.access_status() ->> 'developer')::boolean = false, 'access_status agrees');
select pg_temp.expect_err('select public.admin_shops()', '42501');
select pg_temp.expect_err(format('select public.admin_activity_clear(%L, now())', :'shop'), '42501');
select pg_temp.check((select count(*) = 0 from public.auth_events), 'password only: no rows');
select pg_temp.reset();
select pg_temp.as_dev('aal2');
select pg_temp.check(private.is_developer(), 'with the code: developer');
select pg_temp.check(jsonb_array_length(public.admin_shops()) > 0, 'with the code: admin works');
select pg_temp.reset();

-- shop members are not touched
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(private.second_code_ok() and not private.is_developer(), 'owner unchanged');
select pg_temp.reset();
select 'ALL OK';
