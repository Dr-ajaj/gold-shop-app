-- Scenario test for 20261231000000_v162_feature_limits.sql (run with supabase/tests/run.sh).
-- No row = no limit; the hub sets the numbers; new pieces, categories and
-- designs stop at them; edits, sold pieces and returns never do.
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


\ir ../migrations/20261231000000_v162_feature_limits.sql
\ir ../migrations/20261231000000_v162_feature_limits.sql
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


create or replace function pg_temp.add(p_n int, p_cat text, p_name text) returns void language sql as $$
  insert into public.display_pieces (id, shop_id, name, category, karat, weight)
  values (('50000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid, (select shop_id from public.members where email = 'owner@x.com'), p_name, p_cat, 21, 3);
$$;
create or replace function pg_temp.left_out(p_n int, p_cat text, p_name text, p_hint text, p_max text) returns text language plpgsql as $$
declare h text; d text;
begin
  perform pg_temp.add(p_n, p_cat, p_name);
  raise exception 'EXPECTED the limit % but it was saved', p_hint using errcode = 'XX000';
exception when sqlstate 'P0001' then
  get stacked diagnostics h = pg_exception_hint, d = pg_exception_detail;
  if sqlerrm <> 'feature_limit_reached' or h <> p_hint or d <> p_max then raise exception 'got % % %', sqlerrm, h, d using errcode = 'XX000'; end if;
  return 'ok CHECK stopped at ' || p_hint || ' ' || d;
end $$;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'display_pieces', 'on') is not null, 'pieces opened');
select pg_temp.check((select f -> 'limits' = 'null'::jsonb and f -> 'limit_keys' = '["categories","pieces","designs"]'::jsonb
  from jsonb_array_elements(public.admin_features(:'shop') -> 'features') f where f ->> 'key' = 'display_pieces'), 'hub: no numbers yet, three can be set');
select pg_temp.check((select f -> 'limit_keys' = '[]'::jsonb from jsonb_array_elements(public.admin_features(:'shop') -> 'features') f where f ->> 'key' = 'workshop'), 'other tools have none');
select pg_temp.reset();

-- ---------- no row: no limit ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_features() -> 'limits' = '{}'::jsonb, 'app: no limits');
select pg_temp.add(1, 'rings', 'خاتم ناعم');
select pg_temp.add(2, 'bracelets', 'سوار');
select pg_temp.expect_err(format($q$select public.admin_set_feature_limits(%L, 'display_pieces', null, '{}')$q$, :'shop'), '42501');
select pg_temp.expect_err($q$select * from public.shop_feature_limits$q$, '42501');
select pg_temp.reset();

-- ---------- the hub sets them ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.expect_err(format($q$select public.admin_set_feature_limits(%L, 'workshop', null, '{}')$q$, :'shop'), '22023');
select pg_temp.expect_err(format($q$select public.admin_set_feature_limits(%L, 'display_pieces', null, '{"x":1}')$q$, :'shop'), '22023');
select pg_temp.expect_err(format($q$select public.admin_set_feature_limits(%L, 'display_pieces', null, '{"pieces":0}')$q$, :'shop'), '22023');
select pg_temp.expect_err(format($q$select public.admin_set_feature_limits(%L, 'display_pieces', null, '{"pieces":"9"}')$q$, :'shop'), '22023');
select pg_temp.expect_err(format($q$select public.admin_set_feature_limits(%L, 'display_pieces', null, '{"pieces":1.5}')$q$, :'shop'), '22023');
select pg_temp.check((select f -> 'limits' = '{"version":"basic","values":{"categories":2,"pieces":5}}'::jsonb
  from jsonb_array_elements(public.admin_set_feature_limits(:'shop', 'display_pieces', 'basic', '{"categories":2,"pieces":5,"designs":null}') -> 'features') f
  where f ->> 'key' = 'display_pieces'), 'hub: version and numbers saved');
select pg_temp.reset();

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_features() -> 'limits' = '{"display_pieces":{"categories":2,"pieces":5}}'::jsonb, 'app: gets the numbers');
select pg_temp.left_out(3, 'chains', 'سلسلة', 'categories', '2');
select pg_temp.add(3, 'rings', 'خاتم مشغول');
select pg_temp.add(4, 'rings', 'خاتم  ناعم ');
select pg_temp.add(5, 'bracelets', 'سوار');
select pg_temp.left_out(6, 'rings', 'خاتم', 'pieces', '5');
-- an edit, also through the app's upsert, is not a new piece
insert into public.display_pieces (id, shop_id, name, category, karat, weight) values ('50000000-0000-0000-0000-000000000005', :'shop', 'سوار مبروم', 'bracelets', 21, 9)
  on conflict (id) do update set name = excluded.name, weight = excluded.weight;
select pg_temp.expect_err($q$update public.display_pieces set category = 'chains' where id = '50000000-0000-0000-0000-000000000005'$q$, 'P0001');
-- sold: a place is free; returned over the limit: still comes back
insert into public.sales (id, shop_id, karat, price, weight, received_usd) values ('30000000-0000-0000-0000-000000000001', :'shop', 21, 100, 3, 350);
select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001');
select pg_temp.add(6, 'rings', 'خاتم ناعم');
update public.sales set returned_at = now() where id = '30000000-0000-0000-0000-000000000001';
select pg_temp.check((select count(*) = 6 from public.display_pieces where sale_id is null and deleted_at is null), 'a returned piece comes back over the limit');
select pg_temp.left_out(7, 'rings', 'خاتم ناعم', 'pieces', '5');
update public.display_pieces set deleted_at = now() where id in ('50000000-0000-0000-0000-000000000005', '50000000-0000-0000-0000-000000000006');
select pg_temp.add(7, 'rings', 'خاتم ناعم');
select pg_temp.expect_err($q$update public.display_pieces set deleted_at = null where id = '50000000-0000-0000-0000-000000000006'$q$, 'P0001');
select pg_temp.reset();

-- ---------- designs: same category and name = one ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature_limits(:'shop', 'display_pieces', null, '{"designs":3}') is not null, 'own numbers: designs only');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(distinct private_name) = 3 from (select category || btrim(regexp_replace(name, '\s+', ' ', 'g')) as private_name from public.display_pieces where deleted_at is null) x), 'three designs on display');
select pg_temp.add(8, 'rings', ' خاتم ناعم');
select pg_temp.left_out(9, 'rings', 'خاتم جديد', 'designs', '3');
select pg_temp.expect_err($q$update public.display_pieces set name = 'اسم آخر' where id = '50000000-0000-0000-0000-000000000001'$q$, 'P0001');
update public.display_pieces set weight = 4 where id = '50000000-0000-0000-0000-000000000001';
select pg_temp.reset();
-- lowering a limit removes nothing
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature_limits(:'shop', 'display_pieces', null, '{"pieces":1}') is not null, 'limit lowered');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 6 from public.display_pieces where deleted_at is null), 'nothing was removed');
update public.display_pieces set weight = 5 where deleted_at is null;
select pg_temp.reset();
-- another shop has its own (none)
select pg_temp.check((select count(*) = 1 from public.shop_feature_limits), 'one row, one shop');
\echo ALL OK
