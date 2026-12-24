-- Scenario test for 20270101000000_v163_piece_barcode.sql (run with supabase/tests/run.sh).
-- Pieces keep a code, two pieces may share one, staff can't write it, the
-- switch reaches the app and existing pieces are untouched.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid, p_sess uuid) returns void language plpgsql as $$
begin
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

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'display_pieces', 'on'), (:'shop', 'piece_barcode', 'on')
on conflict (shop_id, feature) do update set state = excluded.state;
insert into public.display_pieces (id, shop_id, name, category, karat, weight) values
  ('00000000-0000-0000-0000-000000000001', :'shop', 'قديمة', 'rings', 21, 3);

-- the migration again: must run twice without error and keep the rows
\ir ../migrations/20270101000000_v163_piece_barcode.sql
select pg_temp.check((select barcode is null from public.display_pieces where id = '00000000-0000-0000-0000-000000000001'), 'old piece has no code');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000f0a1');
update public.display_pieces set barcode = 'AB-1003' where id = '00000000-0000-0000-0000-000000000001';
insert into public.display_pieces (shop_id, name, category, karat, weight, barcode) values (:'shop', 'نفس الموديل', 'rings', 21, 3.2, 'AB-1003');
select pg_temp.check((select count(*) = 2 from public.display_pieces where barcode = 'AB-1003'), 'two pieces may share a model code');
select pg_temp.expect_err(format('insert into public.display_pieces (shop_id, name, category, karat, weight, barcode) values (%L, ''x'', ''rings'', 21, 1, '''')', :'shop'), '23514');
select pg_temp.expect_err(format('insert into public.display_pieces (shop_id, name, category, karat, weight, barcode) values (%L, ''x'', ''rings'', 21, 1, %L)', :'shop', repeat('9', 513)), '23514');
select pg_temp.check((public.my_features() -> 'open') ? 'piece_barcode', 'the app sees the switch open');

select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-00000000f0c1');
select pg_temp.check((select count(*) = 2 from public.display_pieces where barcode = 'AB-1003'), 'staff read the code');
update public.display_pieces set barcode = 'X';
select pg_temp.check((select count(*) = 0 from public.display_pieces where barcode = 'X'), 'staff cannot change it');

select pg_temp.reset();
update public.shop_features set state = 'off' where shop_id = :'shop' and feature = 'piece_barcode';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000f0a1');
select pg_temp.check(not ((public.my_features() -> 'open') ? 'piece_barcode'), 'switched off from the hub');
select pg_temp.check((public.my_features() -> 'open') ? 'display_pieces', 'the pieces stay open without it');
select pg_temp.reset();
\echo ALL OK
