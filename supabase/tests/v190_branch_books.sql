-- Scenario test for 20270128000000_v190_branch_books.sql (run with supabase/tests/run.sh).
-- One shop, two branches: each has its own expenses, cash close, scrap, workshops
-- and orders; the owner reads both, each manager his own, also in the change log.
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

\ir ../migrations/20270128000000_v190_branch_books.sql
\ir ../migrations/20270128000000_v190_branch_books.sql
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

-- What one person writes in a day; p_n makes the ids.
create or replace function pg_temp.books(p_shop uuid, p_n int) returns void language plpgsql as $$
declare i text := lpad(p_n::text, 12, '0');
begin
  insert into public.expenses (id, shop_id, category, amount_usd) values (('e0000000-0000-0000-0000-' || i)::uuid, p_shop, 'إيجار', 100 * p_n);
  insert into public.cash_closes (id, shop_id, date, expected, counted) values (('c1000000-0000-0000-0000-' || i)::uuid, p_shop, '2027-02-01', '{"cash_sar": 1000}', jsonb_build_object('cash_sar', 1000 - 10 * p_n));
  insert into public.scrap_purchases (id, shop_id, karat, weight, total) values (('5c000000-0000-0000-0000-' || i)::uuid, p_shop, 21, p_n, 50);
  insert into public.workshops (id, shop_id, name) values (('a0000000-0000-0000-0000-' || i)::uuid, p_shop, 'ورشة ' || p_n);
  insert into public.workshop_moves (id, shop_id, workshop_id, kind, karat, weight) values (('a1000000-0000-0000-0000-' || i)::uuid, p_shop, ('a0000000-0000-0000-0000-' || i)::uuid, 'out', 21, 5);
  insert into public.shop_orders (id, shop_id, kind, title) values (('d0000000-0000-0000-0000-' || i)::uuid, p_shop, 'custom', 'طلب ' || p_n);
end $$;
create or replace function pg_temp.seen() returns text language sql as $$
  select concat_ws(' ', (select count(*) from public.expenses), (select count(*) from public.cash_closes where deleted_at is null), (select count(*) from public.scrap_purchases),
    (select count(*) from public.workshops), (select count(*) from public.workshop_moves), (select count(*) from public.shop_orders)) $$;

-- one shop, before any branch
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', k, 'on') is not null, k || ' on') from unnest(array['expenses', 'cashbox', 'scrap', 'workshop', 'custom_orders', 'display_pieces']) k;
select pg_temp.owner();
select pg_temp.books(:'shop', 1);
insert into public.stock_opening (shop_id, karat, grams) values (:'shop', 21, 300) on conflict (shop_id, karat) do update set grams = excluded.grams;
insert into public.cash_closes (id, shop_id, date, expected, counted) values ('c1000000-0000-0000-0000-0000000000aa', :'shop', '2027-02-01', '{"cash_sar": 1000}', '{"cash_sar": 1000}');
select pg_temp.check(pg_temp.seen() = '1 1 1 1 1 1', 'a second close of the day replaces the first, as before');
select pg_temp.reset();
select pg_temp.check(private.day_summary_text(:'shop', '2027-02-01') = E'لا توجد مبيعات اليوم\nالصندوق: مطابق', 'one shop: the message as it was');
select pg_temp.manager();
select pg_temp.check(pg_temp.seen() = '1 1 1 1 1 1' and (select grams from public.stock_opening where karat = 21) = 300, 'closed: a manager reads as before');
select count(*) as log_before from public.activity_log \gset
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', 'branches', 'on') is not null, 'branches on');
select pg_temp.manager();
select pg_temp.check(pg_temp.seen() = '1 1 1 1 1 1' and (select count(*) from public.activity_log) >= :log_before, 'open and none added yet: the same');

-- two branches; the manager and one seller work in the second
select pg_temp.owner();
insert into public.branches (id, shop_id, name, main) values ('b0000000-0000-0000-0000-000000000001', :'shop', 'العليا', true), ('b0000000-0000-0000-0000-000000000002', :'shop', 'الملز', false);
insert into public.branch_staff (id, shop_id, branch_id) values (:'m_mgr', :'shop', 'b0000000-0000-0000-0000-000000000002'), (:'m_sal', :'shop', 'b0000000-0000-0000-0000-000000000002');
select pg_temp.manager();
select pg_temp.check(pg_temp.seen() = '0 0 0 0 0 0', 'he sees nothing of the main branch');
select pg_temp.check((select count(*) from public.stock_opening) = 0, 'nor its opening grams');
select pg_temp.expect_err(format('insert into public.stock_opening (shop_id, karat, grams) values (%L, 18, 1)', :'shop'), '42501');
select pg_temp.check((select count(*) from public.activity_log where entity in ('expenses', 'cash_closes', 'scrap_purchases', 'workshops', 'workshop_moves', 'shop_orders', 'stock_opening')) = 0, 'nor any of it in the change log');
select pg_temp.expect_err(format('insert into public.branch_of (id, shop_id, branch_id) values (%L, %L, ''b0000000-0000-0000-0000-000000000002'')', x, :'shop'), '42501')
  from unnest(array['e0000000-0000-0000-0000-000000000001', 'c1000000-0000-0000-0000-0000000000aa', '5c000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001']) x;
select pg_temp.books(:'shop', 2);
select pg_temp.check(pg_temp.seen() = '1 1 1 1 1 1', 'he writes his own, and sees them');
insert into public.expenses (id, shop_id, category, amount_usd) values ('e0000000-0000-0000-0000-000000000002', :'shop', 'إيجار', 210) on conflict (id) do update set amount_usd = excluded.amount_usd;
select pg_temp.check((select amount_usd from public.expenses) = 210, 'and edits them');
update public.expenses set amount_usd = 1 where id = 'e0000000-0000-0000-0000-000000000001';
delete from public.expenses where id = 'e0000000-0000-0000-0000-000000000001';
insert into public.sales (id, shop_id, date, karat, price, weight, received_usd) values ('60000000-0000-0000-0000-000000000002', :'shop', '2027-02-01', 21, 100, 2, 200);
select pg_temp.check((select count(*) from public.activity_log where entity = 'expenses') = 2 and (select count(*) from public.activity_log where entity = 'workshop_moves') = 1, 'his own changes are in his log');

-- the owner: both, together and each
select pg_temp.owner();
select pg_temp.check(pg_temp.seen() = '2 2 2 2 2 2', 'the owner reads both, with a cash close of each on the same day');
select pg_temp.check((select amount_usd from public.expenses where id = 'e0000000-0000-0000-0000-000000000001') = 100, 'nobody touched the main branch''s');
select pg_temp.check((select count(*) from public.branch_of where branch_id = 'b0000000-0000-0000-0000-000000000002'
  and id::text ~ '^(e0|c1|5c|a0|d0|60)' ) = 6, 'and knows whose each is');
insert into public.sales (id, shop_id, date, karat, price, weight, received_usd) values ('60000000-0000-0000-0000-000000000001', :'shop', '2027-02-01', 21, 100, 1, 100);
-- he closes the second branch's drawer again: only that one is replaced
insert into public.branch_of (id, shop_id, branch_id) values ('c1000000-0000-0000-0000-0000000000bb', :'shop', 'b0000000-0000-0000-0000-000000000002');
insert into public.cash_closes (id, shop_id, date, expected, counted) values ('c1000000-0000-0000-0000-0000000000bb', :'shop', '2027-02-01', '{"cash_sar": 1000}', '{"cash_sar": 1005}');
select pg_temp.check((select array_agg(id::text order by id) from public.cash_closes where deleted_at is null) = array['c1000000-0000-0000-0000-0000000000aa', 'c1000000-0000-0000-0000-0000000000bb'], 'closing again replaces the close of that branch only');
select pg_temp.check((select count(*) from public.activity_log where entity = 'expenses') = 3, 'his log has everybody''s');
select pg_temp.reset();
select private.day_summary_text(:'shop', '2027-02-01');
select pg_temp.check(private.day_summary_text(:'shop', '2027-02-01') = E'المبيعات: 2 · الوزن: 3.00 جم · المستلم: 1125.00 ر.س\nالعليا: 1 بـ 375.00 ر.س · الصندوق مطابق\nالملز: 1 بـ 750.00 ر.س · الصندوق زائد 5.00 ر.س', 'the evening message: the total, then each branch');

update public.branches set name = 'فرع الرياض حي العليا قرب البرج الكبير' where shop_id = :'shop';
select pg_temp.check(private.day_summary_text(:'shop', '2027-02-01') not like '%ر.س%', 'long names: fewer words, to fit a notification');
update public.branches set name = case when main then 'العليا' else 'الملز' end where shop_id = :'shop';

-- a manager of the main branch reads the main one's, old records included
select pg_temp.owner();
update public.branch_staff set branch_id = 'b0000000-0000-0000-0000-000000000001' where id = :'m_mgr';
select pg_temp.manager();
select pg_temp.check(pg_temp.seen() = '1 1 1 1 1 1' and (select amount_usd from public.expenses) = 100 and (select grams from public.stock_opening where karat = 21) = 300, 'moved to the main branch: its books, and its opening grams');
select pg_temp.owner();
update public.branch_staff set branch_id = null where id = :'m_mgr';
select pg_temp.manager();
select pg_temp.check(pg_temp.seen() = '2 2 2 2 2 2', 'staff of every branch read both');

-- closed again: one shop as before, nothing lost
select pg_temp.dev();
select pg_temp.check(public.admin_set_feature(:'shop', 'branches', 'off') is not null, 'the hub closes the branches');
select pg_temp.owner();
update public.branch_staff set branch_id = 'b0000000-0000-0000-0000-000000000002' where id = :'m_mgr';
select pg_temp.manager();
select pg_temp.check(pg_temp.seen() = '2 2 2 2 2 2', 'he reads the whole shop again');
select pg_temp.reset();
select pg_temp.check(public.server_version() = 190, 'version');
select 'ALL OK';
