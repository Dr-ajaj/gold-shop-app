-- Scenario test for 20270124000000_v186_branches.sql (run with supabase/tests/run.sh).
-- One shop, three branches: each manager reads and writes his own, goods move
-- between them once, and a shop without branches notices nothing.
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

\ir ../migrations/20270124000000_v186_branches.sql
\ir ../migrations/20270124000000_v186_branches.sql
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
create or replace function pg_temp.owner() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1') $$;
create or replace function pg_temp.dev() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1') $$;
create or replace function pg_temp.manager() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-0000000000b1') $$;
create or replace function pg_temp.seller() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-0000000000c1') $$;
create or replace function pg_temp.sale(p_shop uuid, p_n int) returns jsonb language sql as $$
  select public.save_records(p_shop, jsonb_build_array(jsonb_build_object('base', 'new', 'row', jsonb_build_object('id', ('60000000-0000-0000-0000-' || lpad(p_n::text, 12, '0')), 'date', current_date, 'karat', 21, 'price', 100, 'weight', 1, 'received_usd', 110),
    'payments', jsonb_build_array(jsonb_build_object('method', 'cash', 'currency', 'USD', 'amount', 110))))) $$;
delete from public.shop_features where shop_id = :'shop';
select id as m_mgr from public.members where email = 'manager@x.com' \gset
select id as m_sal from public.members where email = 'sales@x.com' \gset

-- before: one shop, everybody as always
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', 'display_pieces', 'on') is not null, 'pieces on');
select pg_temp.owner();
select pg_temp.check(pg_temp.sale(:'shop', 1) is not null, 'a sale before any branch');
insert into public.customers (id, shop_id, name) values ('70000000-0000-0000-0000-000000000001', :'shop', 'عميل');
insert into public.customer_debts (shop_id, customer_id, amount_usd) values (:'shop', '70000000-0000-0000-0000-000000000001', 9);
insert into public.display_pieces (id, shop_id, name, category, karat, weight) select ('80000000-0000-0000-0000-00000000000' || n)::uuid, :'shop', 'خاتم', 'rings', 21, 5 from generate_series(1, 3) n;
select pg_temp.expect_err(format('insert into public.branches (shop_id, name) values (%L, ''فرع'')', :'shop'), '42501');
select pg_temp.manager();
select pg_temp.check((select count(*) from public.sales) = 1 and (select count(*) from public.customer_debts) = 1, 'closed: a manager reads as before');
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', k, 'on') is not null, k || ' on') from unnest(array['branches', 'branch_transfer', 'owner_panel']) k;
select pg_temp.check(public.admin_set_feature_limits(:'shop', 'branches', null, '{"branches": 3}') is not null, 'three branches at most');
select pg_temp.manager();
select pg_temp.check((select count(*) from public.sales) = 1 and private.my_branch(:'shop') is null, 'open and none added yet: the same');
select pg_temp.expect_err(format('insert into public.branches (shop_id, name) values (%L, ''فرع'')', :'shop'), '42501');

-- the owner adds them
select pg_temp.owner();
insert into public.branches (id, shop_id, name, main) values ('b0000000-0000-0000-0000-000000000001', :'shop', 'العليا', true), ('b0000000-0000-0000-0000-000000000002', :'shop', 'الملز', false);
insert into public.branches (id, shop_id, name) values ('b0000000-0000-0000-0000-000000000003', :'shop', 'جدة');
select pg_temp.expect_err(format('insert into public.branches (shop_id, name) values (%L, ''رابع'')', :'shop'), 'P0001');
insert into public.branches (id, shop_id, name) values ('b0000000-0000-0000-0000-000000000003', :'shop', 'فرع جدة') on conflict (id) do update set name = excluded.name;
select pg_temp.check((select name from public.branches where id = 'b0000000-0000-0000-0000-000000000003') = 'فرع جدة', 'renaming works at the limit');
select pg_temp.expect_err(format('insert into public.branches (shop_id, name, main) values (%L, ''x'', true)', :'shop'), 'P0001');
select public.sync_changes(:'shop') ->> 'scope' as scope_owner \gset
select pg_temp.manager();
select pg_temp.check(private.my_branch(:'shop') = 'b0000000-0000-0000-0000-000000000001' and (select count(*) from public.sales) = 1, 'an employee nobody moved is in the main branch, with all it had');
select public.sync_changes(:'shop') ->> 'scope' as scope1 \gset
select pg_temp.owner();
insert into public.branch_staff (id, shop_id, branch_id) values (:'m_mgr', :'shop', 'b0000000-0000-0000-0000-000000000002'), (:'m_sal', :'shop', 'b0000000-0000-0000-0000-000000000002');

-- the manager of the second branch
select pg_temp.manager();
select pg_temp.check(public.sync_changes(:'shop') ->> 'scope' <> :'scope1', 'moved: his device reads all again');
select pg_temp.check((select count(*) from public.sales) = 0 and (select count(*) from public.sale_payments) = 0 and (select count(*) from public.customers) = 0
  and (select count(*) from public.customer_debts) = 0 and (select count(*) from public.display_pieces) = 0, 'he sees nothing of the main branch, not even its payments');
select pg_temp.check(pg_temp.sale(:'shop', 2) is not null, 'he sells');
insert into public.customers (id, shop_id, name) values ('70000000-0000-0000-0000-000000000002', :'shop', 'عميل الملز') on conflict (id) do update set name = excluded.name;
insert into public.branch_of (id, shop_id, branch_id) values ('70000000-0000-0000-0000-000000000002', :'shop', 'b0000000-0000-0000-0000-000000000002') on conflict (id) do update set branch_id = excluded.branch_id;
insert into public.display_pieces (id, shop_id, name, category, karat, weight) values ('80000000-0000-0000-0000-000000000009', :'shop', 'سوار', 'bracelets', 21, 10);
select pg_temp.check((select count(*) from public.sales) = 1 and (select count(*) from public.sale_payments) = 1 and (select count(*) from public.customers) = 1 and (select count(*) from public.display_pieces) = 1, 'and sees his own');
select pg_temp.expect_err(format('insert into public.branch_of (id, shop_id, branch_id) values (gen_random_uuid(), %L, ''b0000000-0000-0000-0000-000000000001'')', :'shop'), '42501');
select pg_temp.expect_err(format('insert into public.branch_of (id, shop_id, branch_id) values (''60000000-0000-0000-0000-000000000001'', %L, ''b0000000-0000-0000-0000-000000000002'')', :'shop'), '42501');
update public.branch_staff set branch_id = null where id = :'m_mgr';
select pg_temp.check(private.my_branch(:'shop') = 'b0000000-0000-0000-0000-000000000002', 'he cannot free himself');
insert into public.branch_stock (shop_id, branch_id, karat, grams) values (:'shop', 'b0000000-0000-0000-0000-000000000002', 21, 400) on conflict (branch_id, karat) do update set grams = excluded.grams;
insert into public.branch_stock (shop_id, branch_id, karat, weighed) values (:'shop', 'b0000000-0000-0000-0000-000000000002', 21, -0.35) on conflict (branch_id, karat) do update set weighed = excluded.weighed;
select pg_temp.check((select grams = 400 and weighed = -0.35 from public.branch_stock), 'his opening grams and his weighing');
select pg_temp.expect_err(format('insert into public.branch_stock (shop_id, branch_id, karat, grams) values (%L, ''b0000000-0000-0000-0000-000000000001'', 21, 1)', :'shop'), '42501');
select pg_temp.seller();
select pg_temp.check(pg_temp.sale(:'shop', 3) is not null, 'a seller of the branch sells');
select pg_temp.check((select count(*) from public.sales) = 1, 'and sees his own of today');
select pg_temp.owner();
select pg_temp.check((select count(*) from public.sales) = 3 and (select count(*) from public.branch_of where id in (select id from public.sales)) = 2, 'the owner sees every branch, and which');

-- moving goods
select pg_temp.manager();
select pg_temp.expect_err(format('insert into public.transfers (shop_id, from_branch, to_branch, grams) values (%L, ''b0000000-0000-0000-0000-000000000002'', ''b0000000-0000-0000-0000-000000000001'', ''[[21, 5]]'')', :'shop'), '42501');
select pg_temp.owner();
select pg_temp.expect_err(format('insert into public.transfers (shop_id, from_branch, to_branch, pieces, grams) values (%L, ''b0000000-0000-0000-0000-000000000001'', ''b0000000-0000-0000-0000-000000000002'', ''{80000000-0000-0000-0000-000000000009}'', ''[[21, 10]]'')', :'shop'), '23514');
insert into public.transfers (id, shop_id, from_branch, to_branch, pieces, grams) values ('c0000000-0000-0000-0000-000000000001', :'shop', 'b0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000002', '{80000000-0000-0000-0000-000000000001,80000000-0000-0000-0000-000000000002}', '[[21, 5], [21, 5]]');
select pg_temp.expect_err(format('insert into public.transfers (shop_id, from_branch, to_branch, pieces, grams) values (%L, ''b0000000-0000-0000-0000-000000000001'', ''b0000000-0000-0000-0000-000000000003'', ''{80000000-0000-0000-0000-000000000001}'', ''[[21, 5]]'')', :'shop'), '23514');
select pg_temp.manager();
select pg_temp.check((select count(*) from public.transfers) = 1 and (select count(*) from public.display_pieces) = 1, 'he sees the goods on the way, not yet his');
select pg_temp.expect_err('select public.receive_transfer(''c0000000-0000-0000-0000-000000000001'')', '42501');
select pg_temp.owner();
update public.branch_staff set can_receive = true where id = :'m_mgr';
select pg_temp.manager();
select public.receive_transfer('c0000000-0000-0000-0000-000000000001') as got \gset
select pg_temp.check(public.receive_transfer('c0000000-0000-0000-0000-000000000001') = :'got' and (select count(*) from public.display_pieces) = 3
  and (select received_by from public.transfers) = '00000000-0000-0000-0000-0000000000b1', 'he confirms once and they are his branch''s');
select pg_temp.expect_err(format('insert into public.transfers (shop_id, from_branch, to_branch, grams, received_at) values (%L, ''b0000000-0000-0000-0000-000000000002'', ''b0000000-0000-0000-0000-000000000001'', ''[[21, 5]]'', now())', :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', '10000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) from public.branches) = 0 and (select count(*) from public.transfers) = 0, 'another shop sees none of it');

-- closed again: one shop as before, nothing lost
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', 'branches', 'off') is not null, 'the hub closes the branches');
select pg_temp.manager();
select pg_temp.check((select count(*) from public.sales) = 3 and (select count(*) from public.branches) = 0, 'he reads the whole shop again');
select pg_temp.check(pg_temp.sale(:'shop', 4) is not null, 'and writes as before');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.branches where shop_id = :'shop') = 3, 'the branches are kept');
select pg_temp.owner();
select pg_temp.check((public.storage_reset(:'shop', 'RESET') ->> 'total')::int > 0, 'reset');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.branch_of) = 0 and (select count(*) from public.branch_stock) = 0 and (select count(*) from public.transfers) = 0, 'and empties them');
select pg_temp.check(private.restore_tables() @> array['branches', 'branch_of', 'branch_stock', 'opening_edits', 'transfers'], 'a copy brings them back');
select pg_temp.check(public.server_version() = 186, 'version');
select 'ALL OK';
