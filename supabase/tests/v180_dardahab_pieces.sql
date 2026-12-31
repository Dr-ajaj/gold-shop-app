-- Scenario test for v180 «المعروضات» on Dar Dahab (run with supabase/tests/run.sh).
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

select pg_temp.check(private.feature_open(:'shop', 'display_pieces'), 'open for the shop');
:own
insert into public.display_pieces (id, shop_id, number, name, category, karat, weight) values
  ('60000000-0000-0000-0000-000000000001', :'shop', 1001, 'خاتم', 'rings', 21, 3.2),
  ('60000000-0000-0000-0000-000000000002', :'shop', 1001, 'سوار', 'bracelets', 18, 9);
select pg_temp.check((select number = 1002 from public.display_pieces where id = '60000000-0000-0000-0000-000000000002'), 'a taken number moves on');
insert into public.sales (id, shop_id, weight, karat, price) values ('70000000-0000-0000-0000-000000000001', :'shop', 3.2, 21, 300);
select public.mark_piece_sold('60000000-0000-0000-0000-000000000001', '70000000-0000-0000-0000-000000000001');
select pg_temp.check((select sale_id is not null from public.display_pieces where id = '60000000-0000-0000-0000-000000000001'), 'sold');
update public.display_pieces set sale_id = null, name = 'خاتم ناعم' where id = '60000000-0000-0000-0000-000000000001';
select pg_temp.check((select sale_id is not null and name = 'خاتم ناعم' from public.display_pieces where id = '60000000-0000-0000-0000-000000000001'), 'an old copy cannot unsell it');
update public.sales set returned_at = now() where id = '70000000-0000-0000-0000-000000000001';
select pg_temp.check((select sale_id is null from public.display_pieces where id = '60000000-0000-0000-0000-000000000001'), 'a returned sale puts it back');
select pg_temp.reset();
:staff
select pg_temp.check((select count(*) = 2 from public.display_pieces), 'staff sees the display');
select pg_temp.expect_err(format($q$insert into public.display_pieces (shop_id, name, category, karat, weight) values (%L, 'x', 'rings', 21, 1)$q$, :'shop'), '42501');
select pg_temp.reset();
\echo ALL OK
