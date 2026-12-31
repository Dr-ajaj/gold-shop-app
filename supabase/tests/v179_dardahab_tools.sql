-- Scenario test for v179 «الأدوات الإضافية» on Dar Dahab (run with supabase/tests/run.sh).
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

select pg_temp.check((select count(*) = 7 from public.features where key in ('wealth','shield','expert_eye','opportunity','vip','seasons','day_summary')), 'seven switches');
select pg_temp.check(private.feature_open(:'shop', 'opportunity') and private.feature_open(:'shop', 'vip') and private.feature_open(:'shop', 'day_summary'), 'open for the shop');

:own
insert into public.customers (id, shop_id, name) values ('50000000-0000-0000-0000-000000000001', :'shop', 'أحمد');
insert into public.customer_occasions (shop_id, customer_id, kind, month, day) values (:'shop', '50000000-0000-0000-0000-000000000001', 'birthday', 1, 5);
insert into public.customer_occasions (shop_id, name, kind, month, day) values (:'shop', 'ذكرى الافتتاح', 'other', 2, 1);
select pg_temp.check((select count(*) = 2 from public.customer_occasions), 'owner keeps occasions');
select pg_temp.expect_err(format($q$insert into public.customer_occasions (shop_id, kind, month, day) values (%L, 'other', 1, 1)$q$, :'shop'), '23514');
insert into public.price_targets (shop_id, karat, down, usd) values (:'shop', 21, false, 120), (:'shop', 18, true, 80), (:'shop', 24, false, 500);
select pg_temp.reset();

:staff
select pg_temp.check((select count(*) = 0 from public.customer_occasions) and (select count(*) = 0 from public.price_targets), 'staff sees neither');
select pg_temp.expect_err(format($q$select public.day_summary_get(%L)$q$, :'shop'), '42501');
select pg_temp.reset();

-- a new price reaches two targets, not the third
insert into public.price_snapshots (shop_id, source, gold) values (:'shop', 'sp_today', '{"21":{"usd_sell":121},"18":{"usd_sell":79}}');
select pg_temp.check((select count(*) = 2 from public.price_targets where hit_at is not null), 'two targets reached');
select pg_temp.check((select hit_at is null from public.price_targets where karat = 24), 'the far one waits');
-- a price typed by hand counts too
insert into public.shop_settings (shop_id, key, value) values (:'shop', 'manual_gold', '{"24":{"usd_sell":501}}')
  on conflict (shop_id, key) do update set value = excluded.value;
select pg_temp.check((select hit_at is not null from public.price_targets where karat = 24), 'typed price reaches it');

:own
select pg_temp.check(public.day_summary_get(:'shop') = '{"enabled": true, "hour": 22}'::jsonb, 'day summary on at 22');
select pg_temp.check(public.day_summary_set(:'shop', true, 21) ->> 'hour' = '21', 'hour changed');
select pg_temp.reset();
select pg_temp.check(private.day_summary_text(:'shop', current_date) = 'لا توجد مبيعات اليوم' || E'\n' || 'الصندوق: لم يُغلق اليوم', 'empty day');
insert into public.cash_closes (shop_id, date, expected, counted) values (:'shop', current_date, '{"usd_cash":100,"syp_cash":5000}', '{"usd_cash":90,"syp_cash":5000}');
select pg_temp.check(private.day_summary_text(:'shop', current_date) like '%ناقص 10.00 $', 'short drawer');
select pg_temp.check((select public.server_version()) >= 179, 'version');
\echo ALL OK
