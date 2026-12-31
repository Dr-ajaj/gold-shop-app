-- Scenario test for v181 «المعرض الحي» and «الألبوم الخاص» on Dar Dahab (run with supabase/tests/run.sh).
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
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;
\set own 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000a1'',''10000000-0000-0000-0000-0000000000a1'');'
\set staff 'select pg_temp.as_user(''00000000-0000-0000-0000-0000000000c1'',''10000000-0000-0000-0000-0000000000c1'');'

insert into public.price_snapshots (shop_id, source, gold) values (:'shop', 'sp_today', '{"21":{"usd_sell":105}}');
:own
insert into public.display_pieces (id, shop_id, number, name, category, karat, weight, making_usd) values
  ('60000000-0000-0000-0000-000000000001', :'shop', 1001, 'خاتم', 'rings', 21, 2, 5),
  ('60000000-0000-0000-0000-000000000002', :'shop', 1002, 'سوار', 'bracelets', 18, 10, 0);
insert into public.show_links (shop_id, kind, token, pieces) values (:'shop', 'tv', 'ABCD23',
  array['60000000-0000-0000-0000-000000000002','60000000-0000-0000-0000-000000000001']::uuid[]);
select pg_temp.reset();
set role anon;
select pg_temp.check(public.show_page('abcd23') -> 'pieces' -> 0 ->> 'price' = '900', 'a karat without its own price follows 21');
select pg_temp.check(public.show_page('ABCD23') -> 'pieces' -> 1 ->> 'price' = '220', 'price is weight times gram plus making');
select pg_temp.check(public.show_page('ZZZZ99') is null, 'no such link');
reset role;
select pg_temp.expect_err($q$set role anon; select count(*) from public.show_links$q$, '42501');
reset role;
:staff
select pg_temp.check((select count(*) = 0 from public.show_links), 'staff sees no links');
select pg_temp.reset();
update public.shop_features set state = 'off' where shop_id = :'shop' and feature = 'showcase';
select pg_temp.check(public.show_page('ABCD23') is null, 'a closed switch shows nothing');
\echo ALL OK
