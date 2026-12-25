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

create or replace function pg_temp.dev(p_shop uuid, p_label text) returns uuid language sql security definer as
 $$ select a.id from public.device_approvals a where a.shop_id = p_shop and a.device_id = p_label $$;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;
insert into auth.sessions (id, user_id) values
 ('10000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000a1'),
 ('10000000-0000-0000-0000-0000000000a2','00000000-0000-0000-0000-0000000000a1'),
 ('10000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000c1');
\set o1 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000a1'',''10000000-0000-0000-0000-0000000000a1'');'
\set o2 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000a1'',''10000000-0000-0000-0000-0000000000a2'');'
\set s1 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000c1'',''10000000-0000-0000-0000-0000000000c1'');'

:s1
select public.register_device('sales-phone-00000001', 'android', 'A54', 40);
select pg_temp.check(public.device_ping(), 'staff session alive');
select pg_temp.expect_err($$select public.owner_sign_out_all('$$ || :'shop' || $$')$$, '42501');
:o1
select public.register_device('owner-phone-00000001', 'android', 'Pixel', 40);
select public.owner_sign_out_all(:'shop') \g /dev/null
select pg_temp.check(public.device_ping(), 'the asking device stays');
:o2
select pg_temp.check(not public.device_ping(), 'owner''s other device is out');
:s1
select pg_temp.check(not public.device_ping(), 'staff is out');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from auth.sessions), 'one session left');
select 'ALL OK';
