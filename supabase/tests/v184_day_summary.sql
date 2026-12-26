-- Scenario test for 20270122000000_v184_day_summary.sql (run with supabase/tests/run.sh).
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', false);
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role','authenticated',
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

-- The runner skips pg_net migrations: stand-ins for what the sender touches.
select to_regnamespace('net') is null as nonet \gset
\if :nonet
  \ir stub_extensions.sql
\endif
create table if not exists public.push_tokens (token text primary key, user_id uuid, shop_id uuid);
\ir ../migrations/20270122000000_v184_day_summary.sql
\ir ../migrations/20270122000000_v184_day_summary.sql
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
insert into public.members (shop_id, email, role, user_id) values (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.day_summary_get(:'shop') = '{"enabled": true, "hour": 22}'::jsonb, 'default on at 22');
select pg_temp.check(public.day_summary_set(:'shop', false, 21) = '{"enabled": false, "hour": 21}'::jsonb, 'owner switches it off');
select pg_temp.check(public.day_summary_set(:'shop', true, 22) ->> 'enabled' = 'true', 'and on again');
select pg_temp.expect_err(format('select public.day_summary_set(%L, true, 24)', :'shop'), '22023');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1');
select pg_temp.expect_err(format('select public.day_summary_get(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.day_summary_set(%L, false, 3)', :'shop'), '42501');
select pg_temp.expect_err('select public.admin_set_web_previous(true)', '42501');
select pg_temp.expect_err(format('select private.day_summary_text(%L, current_date)', :'shop'), '42501');

select pg_temp.reset();
set role anon;
select pg_temp.check(public.web_channel() = '{"previous": false}'::jsonb, 'anyone reads the channel');
reset role;
insert into public.app_config (key, value) values ('web_previous', 'true') on conflict (key) do update set value = excluded.value;
select pg_temp.check(public.web_channel() = '{"previous": true}'::jsonb, 'channel follows the hub');

select pg_temp.check(private.day_summary_text(:'shop', '2027-02-01') = E'لا توجد مبيعات اليوم\nالصندوق: لم يُغلق اليوم', 'empty day');
insert into public.sales (shop_id, date, karat, price, weight, received_usd) values
 (:'shop', '2027-02-01', 21, 100, 10.5, 1200), (:'shop', '2027-02-01', 21, 100, 2, 250);
insert into public.sales (shop_id, date, karat, price, weight, received_usd, returned_at) values (:'shop', '2027-02-01', 21, 100, 99, 9000, now());
insert into public.cash_closes (shop_id, date, expected, counted) values
 (:'shop', '2027-02-01', '{"cash_sar": 5000, "mada_sar": 100}', '{"cash_sar": 4850, "mada_sar": 100}');
select private.day_summary_text(:'shop', '2027-02-01');
select pg_temp.check(private.day_summary_text(:'shop', '2027-02-01') =
  E'المبيعات: 2 · الوزن: 12.50 جم · المستلم: 5437.50 ر.س\nالصندوق: ناقص 150.00 ر.س', 'sales and a short drawer');

-- Sending: only at the chosen hour, once a day, only with Vault secrets and a device.
select pg_temp.check(private.send_day_summaries('2027-02-01 19:00Z') = 0, 'nothing without the hub link');
select vault.create_secret('https://x.test', 'hub_push_url'), vault.create_secret('s', 'hub_push_secret'), vault.create_secret('dd', 'hub_push_shop');
select pg_temp.check(private.send_day_summaries('2027-02-01 19:00Z') = 0, 'nothing without a device');
insert into public.push_tokens (token, user_id, shop_id) values (repeat('t', 30), '00000000-0000-0000-0000-0000000000a1', :'shop');
select pg_temp.check(private.send_day_summaries('2027-02-01 18:00Z') = 0, 'not before the hour');
select pg_temp.check(private.send_day_summaries('2027-02-01 19:00Z') = 1, '22:00 Riyadh');
select pg_temp.check(private.send_day_summaries('2027-02-01 19:00Z') = 0, 'once a day');
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'day_summary', 'off');
select pg_temp.check(private.send_day_summaries('2027-02-02 19:00Z') = 0, 'the hub switch stops it');
select 'ALL OK v184';
