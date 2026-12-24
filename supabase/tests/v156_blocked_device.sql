-- Scenario test for 20261225000000_v156_blocked_device.sql (run with supabase/tests/run.sh).
-- A blocked device reads and writes nothing; the same account on another
-- device, and an old build with no device id, keep working; unblock restores.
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
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active)
  values (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;

-- owner on device 1 (session ..a1) and device 2 (session ..a2); sales on ..c1
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.register_device('device-one-0000000001');
insert into public.customers (shop_id, name) values (:'shop', 'before');
select pg_temp.check((select count(*) = 1 from public.customers), 'device 1 reads before the block');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select public.register_device('device-sales-000000001');

select pg_temp.reset();
update public.client_devices set blocked = true where device_id in ('device-one-0000000001','device-sales-000000001');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 0 from public.customers), 'blocked: no customers');
select pg_temp.check((select count(*) = 0 from public.shop_settings), 'blocked: no settings');
select pg_temp.check((select count(*) = 0 from public.price_snapshots), 'blocked: no prices');
select pg_temp.expect_err($$insert into public.customers (shop_id, name) values ('$$ || :'shop' || $$', 'no')$$, '42501');
with u as (update public.customers set name = 'changed' returning 1) select pg_temp.check(count(*) = 0, 'blocked: no update') from u;
with d as (delete from public.customers returning 1) select pg_temp.check(count(*) = 0, 'blocked: no delete') from d;
select pg_temp.expect_err($$select public.owner_join_requests('$$ || :'shop' || $$')$$, '42501');
select pg_temp.expect_err($$select public.storage_reset('$$ || :'shop' || $$', 'RESET')$$, '42501');
select pg_temp.check(public.access_status()->>'blocked' = 'true', 'app is told it is blocked');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check((select count(*) = 0 from public.customers), 'blocked sales device: no customers');
select pg_temp.expect_err($$insert into public.customers (shop_id, name) values ('$$ || :'shop' || $$', 'no')$$, '42501');

-- same account, another device
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a2');
select public.register_device('device-two-0000000002');
select pg_temp.check((select name = 'before' from public.customers), 'other device: reads, data untouched');
insert into public.customers (shop_id, name) values (:'shop', 'from device 2');
-- old build: no device id
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a9');
select pg_temp.check((select count(*) = 2 from public.customers), 'old build without device id keeps working');

select pg_temp.reset();
update public.client_devices set blocked = false;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 2 from public.customers), 'unblocked: back');
insert into public.customers (shop_id, name) values (:'shop', 'after');
select pg_temp.reset();
\echo ALL OK
