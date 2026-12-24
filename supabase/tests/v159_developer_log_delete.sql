-- Scenario test for 20261228000000_v159_developer_log_delete.sql (run with supabase/tests/run.sh).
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
delete from public.activity_log;
insert into public.activity_log (id, shop_id, action, entity, at) values
 ('20000000-0000-0000-0000-000000000001', :'shop', 'add', 'sales', now() - interval '400 days'),
 ('20000000-0000-0000-0000-000000000002', :'shop', 'edit', 'sales', now() - interval '1 day'),
 ('20000000-0000-0000-0000-000000000003', :'shop', 'delete', 'sales', now() - interval '1 hour');

-- the owner can neither delete through the functions nor directly, nor edit
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format('select public.admin_activity_delete(%L, %L)', :'shop', '20000000-0000-0000-0000-000000000001'), '42501');
select pg_temp.expect_err(format('select public.admin_activity_clear(%L, now())', :'shop'), '42501');
do $$ begin
  begin delete from public.activity_log; exception when insufficient_privilege then null; end;
  begin update public.activity_log set entity = 'x'; exception when insufficient_privilege then null; end;
end $$;
select pg_temp.reset();
select pg_temp.check((select count(*) = 3 and bool_and(entity = 'sales') from public.activity_log), 'owner changed nothing');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_activity_delete(:'shop', '20000000-0000-0000-0000-000000000003') = 1, 'delete one');
select pg_temp.check(public.admin_activity_clear(:'shop', now() - interval '183 days') = 1, 'delete old');
select pg_temp.expect_err(format('select public.admin_activity_clear(%L, null)', :'shop'), '22004');
select pg_temp.check(public.admin_activity_clear(:'shop', now() + interval '1 day') = 1, 'clear all');
select 'ALL OK';
