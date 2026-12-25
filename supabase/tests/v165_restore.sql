-- Scenario test for 20270103000000_v165_restore.sql (run with supabase/tests/run.sh).
-- Only the owner, only into an empty shop, all or nothing, and every row as it was.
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


\ir ../migrations/20270103000000_v165_restore.sql
\ir ../migrations/20270103000000_v165_restore.sql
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

create temp table d1 as select $j${"rows": {
 "customers": [{"id": "c0000000-0000-0000-0000-000000000001", "name": "زبون", "phone": "05", "notes": "", "created_at": "2026-01-02T03:04:05.123456Z"}],
 "customer_debts": [{"id": "d0000000-0000-0000-0000-000000000001", "customer_id": "c0000000-0000-0000-0000-000000000001", "date": "2026-01-02", "amount_usd": 12.3456789, "note": "", "created_at": null}],
 "sales": [{"id": "a0000000-0000-0000-0000-000000000001", "date": "2026-01-03", "karat": 21, "price": 87.5, "weight": 3.51, "received_usd": 333.3333333333, "fee": 0.02, "note": "x", "customer_id": "c0000000-0000-0000-0000-000000000001", "debt_usd": 5, "created_by": "99999999-0000-0000-0000-0000000000a1", "created_at": "2026-01-03T10:00:00Z", "updated_at": "2026-01-04T10:00:00Z", "deleted_at": null, "returned_at": "2026-01-05T10:00:00Z"},
           {"id": "a0000000-0000-0000-0000-000000000002", "date": "2026-01-03", "karat": 18, "price": 75, "weight": 1, "received_usd": 80, "fee": 0, "note": "", "customer_id": null, "debt_usd": 0, "created_by": "99999999-0000-0000-0000-0000000000ff", "created_at": "2026-01-03T11:00:00Z", "deleted_at": "2026-01-06T10:00:00Z"}],
 "sale_payments": [{"sale_id": "a0000000-0000-0000-0000-000000000001", "method": "mada", "currency": "SAR", "amount": 1250, "rate": 3.75, "is_change": false}],
 "debt_payments": [{"id": "e0000000-0000-0000-0000-000000000001", "customer_id": "c0000000-0000-0000-0000-000000000001", "sale_id": null, "debt_id": "d0000000-0000-0000-0000-000000000001", "amount_usd": 2, "amount": 7.5, "currency": "SAR", "method": "cash", "rate": 3.75, "paid_at": "2026-01-07T10:00:00Z", "note": ""}],
 "stock_opening": [{"karat": 21, "grams": 100.5}],
 "display_pieces": [{"id": "b0000000-0000-0000-0000-000000000001", "number": 1007, "name": "خاتم", "category": "rings", "karat": 21, "weight": 3, "making_usd": 4, "photo_path": null, "sale_id": "a0000000-0000-0000-0000-000000000001", "deleted_at": null, "created_at": "2026-01-01T00:00:00Z"}],
 "shop_settings": [{"key": "display_currency", "value": "SAR"}]},
 "people": {"99999999-0000-0000-0000-0000000000a1": "Manager@x.com"}}$j$::jsonb as d;
grant select on d1 to authenticated, anon;
select d::text as d1 from d1 \gset
delete from public.activity_log;
insert into public.shop_feature_limits (shop_id, feature, limits) values (:'shop', 'display_pieces', '{"pieces": 0}');

select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select pg_temp.expect_err(format('select public.restore_shop(%L, %L)', :'shop', :'d1'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1','10000000-0000-0000-0000-0000000000e1');
select pg_temp.expect_err(format('select public.restore_shop(%L, %L)', :'shop', :'d1'), '42501');
select pg_temp.reset();
set role anon;
select pg_temp.expect_err(format('select public.restore_shop(%L, %L)', :'shop', :'d1'), '42501');
reset role;

select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format('select public.restore_shop(%L, ''{}'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.restore_shop(%L, ''{"rows": {"members": []}}'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.restore_shop(%L, ''{"rows": {"customers": [{"id": "c0000000-0000-0000-0000-000000000009", "name": "a", "colour": 1}]}}'')', :'shop'), '22023');
-- a customer is fine, the sale after it is not: neither stays
select pg_temp.expect_err(format('select public.restore_shop(%L, ''{"rows": {"customers": [{"id": "c0000000-0000-0000-0000-000000000009", "name": "a"}], "sales": [{"id": "a0000000-0000-0000-0000-000000000009", "date": "2026-01-01", "karat": 99, "price": 1, "weight": 1, "received_usd": 1}]}}'')', :'shop'), '23514');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.customers) = 0, 'a failed restore leaves nothing');
select pg_temp.check(not exists (select 1 from pg_trigger where not tgisinternal and tgenabled = 'D'), 'and no trigger off');

select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.restore_shop(:'shop', :'d1') as r \gset
select pg_temp.check((:'r'::jsonb ->> 'sales')::int = 2 and (:'r'::jsonb ->> 'customers')::int = 1 and (:'r'::jsonb ->> 'sale_payments')::int = 1, 'counts come back');
select pg_temp.expect_err(format('select public.restore_shop(%L, %L)', :'shop', :'d1'), 'GS409');
select pg_temp.reset();
select pg_temp.check(not exists (select 1 from pg_trigger where not tgisinternal and tgenabled = 'D'), 'every trigger is on again');
select pg_temp.check((select created_at = '2026-01-03T10:00:00Z' and updated_at = '2026-01-04T10:00:00Z' and returned_at = '2026-01-05T10:00:00Z'
  and received_usd = 333.3333333333 and created_by = '00000000-0000-0000-0000-0000000000b1' and shop_id = :'shop' from public.sales where karat = 21), 'the sale is as it was, and its seller is known here');
select pg_temp.check((select deleted_at is not null and created_by = '99999999-0000-0000-0000-0000000000ff' from public.sales where karat = 18), 'a deleted sale stays deleted, an unknown seller keeps his id');
select pg_temp.check((select created_at is not null from public.customer_debts), 'an empty date gets the default');
select pg_temp.check((select number = 1007 and sale_id is not null from public.display_pieces), 'the piece keeps its number and its sale, past any limit');
select pg_temp.check((select grams = 100.5 from public.stock_opening where shop_id = :'shop' and karat = 21), 'opening stock');
select pg_temp.check((select value = '"SAR"' from public.shop_settings where key = 'display_currency'), 'settings');
select pg_temp.check((select count(*) from public.activity_log) = 0, 'no log flood');

-- the shop works as usual afterwards
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
insert into public.expenses (shop_id, date, category, amount_usd) values (:'shop', '2026-01-08', 'أخرى', 3);
select pg_temp.reset();
select pg_temp.check((select created_by = '00000000-0000-0000-0000-0000000000a1' from public.expenses) and (select count(*) from public.activity_log) = 1, 'stamps and log work again');

-- a big shop fits in one call
select jsonb_build_object('rows', jsonb_build_object('sales', (select jsonb_agg(jsonb_build_object('id', gen_random_uuid(), 'date', '2026-02-01', 'karat', 21, 'price', 80, 'weight', 2, 'received_usd', 170,
  'fee', 0.01, 'note', 'ملاحظة', 'customer_id', null, 'debt_usd', 0, 'created_by', gen_random_uuid(), 'created_at', now(), 'updated_at', null, 'deleted_at', null, 'returned_at', null, 'exchange_id', null)) from generate_series(1, 30000)))) as big \gset
create temp table big (d jsonb); insert into big values (:'big'); grant select on big to authenticated;
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1','10000000-0000-0000-0000-0000000000e1');
select clock_timestamp() as t0 \gset
select pg_temp.check((public.restore_shop(:'shop2', (select d from big)) ->> 'sales')::int = 30000, '30000 sales');
select pg_temp.check(clock_timestamp() - :'t0'::timestamptz < interval '8 seconds', 'within the server''s time for one call: ' || (clock_timestamp() - :'t0'::timestamptz));
select pg_temp.reset();
select 'ALL OK v165';
