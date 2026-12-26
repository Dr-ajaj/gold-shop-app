-- Scenario test for 20270118000000_v180_switches_name.sql (run with supabase/tests/run.sh).
-- What the developer opens or closes in the hub is what the shop gets, and the
-- shop's name follows the hub.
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
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;

\ir ../migrations/20270118000000_v180_switches_name.sql
\ir ../migrations/20270118000000_v180_switches_name.sql
insert into public.developers (email) values ('dev@example.com') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b1','manager@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c2','sales2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000f1','viewer@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e1','owner2@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
insert into public.shops (name_ar, customer_no) values ('محل ثانٍ', 2) returning id as shop2 \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'manager@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'sales2@x.com', 'sales', '00000000-0000-0000-0000-0000000000c2', true),
  (:'shop', 'viewer@x.com', 'viewer', '00000000-0000-0000-0000-0000000000f1', true),
  (:'shop2', 'owner2@x.com', 'owner', '00000000-0000-0000-0000-0000000000e1', true);
set session_replication_role = origin;

insert into auth.sessions (id, user_id) values ('10000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a1') on conflict do nothing;
update public.features set released = false where key = 'workshop';
update public.shops set plan = null where id = :'shop';
delete from public.shop_features where shop_id = :'shop';

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'workshop', 'on') is not null, 'workshop on, not released');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_features() -> 'open' ? 'workshop', 'the shop gets it');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'workshop', 'auto') is not null, 'workshop by plan');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(not (public.my_features() -> 'open' ? 'workshop'), 'not released: the plan alone does not open it');

select pg_temp.reset();
-- Every tool: on opens, off closes, whatever its release says.
do $t$
declare k text; v uuid := (select shop_id from public.members where email = 'owner@x.com');
begin
  for k in select key from public.features loop
    perform pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
    perform public.admin_set_feature(v, k, 'on');
    perform pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
    if not (public.my_features() -> 'open' ? k) then raise exception '% stays closed', k; end if;
    perform pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
    perform public.admin_set_feature(v, k, 'off');
    perform pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
    if public.my_features() -> 'open' ? k then raise exception '% stays open', k; end if;
  end loop;
end $t$;
select pg_temp.check(true, 'every switch works both ways');

-- The name.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_shop_name(:'shop', '  مجوهرات الاختبار ') = 'مجوهرات الاختبار', 'renamed');
select pg_temp.expect_err(format('select public.admin_set_shop_name(%L, %L)', :'shop', '  '), '22023');
select pg_temp.expect_err(format('select public.admin_set_shop_name(%L, %L)', gen_random_uuid(), 'محل'), '22023');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.access_status() -> 'license' ->> 'name_ar' = 'مجوهرات الاختبار', 'the app reads the new name');
select pg_temp.expect_err(format('select public.admin_set_shop_name(%L, %L)', :'shop', 'غيره'), '42501');
select pg_temp.reset();
select pg_temp.check((select name_ar from public.shops where id = :'shop2') = 'محل ثانٍ', 'the other shop keeps its name');
select 'ALL OK';
