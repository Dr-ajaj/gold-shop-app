-- Scenario test for 20261202900000_v135_hide_developer_member.sql (run with supabase/tests/run.sh).
-- The developer's member row is hidden from the shop's owner / manager
-- (members_select) and cannot be changed or removed by anyone but the
-- developer (members_guard_developer); other rows behave as before.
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
 ('00000000-0000-0000-0000-0000000000b1','manager@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
set session_replication_role = replica; -- fixture rows without the member guards
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'manager@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'Dr.MohammedAjaj@gmail.com', 'owner', '00000000-0000-0000-0000-0000000000d1', true);
set session_replication_role = origin;
select id as dev_row from public.members where lower(email) = 'dr.mohammedajaj@gmail.com' \gset
select id as sales_row from public.members where email = 'sales@x.com' \gset

-- owner: sees every staff row but the developer's
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) from public.members) = 3, 'owner sees 3 rows');
select pg_temp.check(not exists (select 1 from public.members where id = :'dev_row'), 'owner cannot see developer row');
-- direct update / delete of the hidden row touch nothing
update public.members set role = 'viewer' where id = :'dev_row';
delete from public.members where id = :'dev_row';
-- other rows stay editable
update public.members set role = 'viewer' where id = :'sales_row';
select pg_temp.reset();
select pg_temp.check((select role = 'owner' from public.members where id = :'dev_row'), 'developer row untouched by owner');
select pg_temp.check((select role = 'viewer' from public.members where id = :'sales_row'), 'owner still edits staff');

-- manager: same view
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select pg_temp.check(not exists (select 1 from public.members where id = :'dev_row'), 'manager cannot see developer row');
select pg_temp.check(exists (select 1 from public.members where email = 'owner@x.com'), 'manager sees owner');
select pg_temp.reset();

-- staff member: still only his own row
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check((select count(*) from public.members) = 1, 'staff sees own row only');
select pg_temp.reset();

-- developer: sees his own row (and, as owner there, the others)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(exists (select 1 from public.members where id = :'dev_row'), 'developer sees own row');
update public.members set active = true where id = :'dev_row';
select pg_temp.reset();

-- the guard itself: a caller that is not the developer (no JWT / security
-- definer path) is refused on update and delete of the developer row
select pg_temp.expect_err($q$update public.members set role = 'viewer' where id = '$q$ || :'dev_row' || $q$'$q$, '42501');
select pg_temp.expect_err($q$delete from public.members where id = '$q$ || :'dev_row' || $q$'$q$, '42501');
select pg_temp.check((select count(*) from public.members where id = :'dev_row') = 1, 'developer row still there');
-- ordinary rows are not affected by the guard
update public.members set role = 'sales' where id = :'sales_row';
select 'ALL OK';
