-- Scenario test for 20270205000000_v198_price_screen_market.sql (run with supabase/tests/run.sh).
-- «شاشة الأسعار» link: the shop's market (riyals as before, or the Syrian pound).
\set ON_ERROR_STOP 1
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

\ir ../migrations/20270205000000_v198_price_screen_market.sql
\ir ../migrations/20270205000000_v198_price_screen_market.sql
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
update private.world_gold set ounce = 4350, at = now();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'showcase', 'on') is not null, 'the hub opens the screen');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
insert into public.show_links (shop_id, kind, token) values (:'shop', 'prices', 'P5W8NA');
select pg_temp.reset();
-- 24 sell 102.40 $ from الليرة اليوم, the authority's lira grams for 21, the dollar 110 / 112.
set session_replication_role = replica;
insert into public.price_snapshots (shop_id, source, gold, taken_at) values
  (:'shop', 'sp_today', '{"21": {"usd_buy": 90, "usd_sell": 95}}', now() - interval '2 hours'),
  (:'shop', 'sp_today', '{"24": {"usd_buy": 101, "usd_sell": 102.4}, "21": {"usd_buy": 90, "usd_sell": 95, "syp_buy": 16350, "syp_sell": 16650}}', now() - interval '1 minute'),
  (:'shop', 'world', '{"21": {"usd_buy": 122.3737, "usd_sell": 122.3737}}', now() - interval '3 minutes');
insert into public.price_snapshots (shop_id, source, gold, usd_buy, usd_sell, taken_at) values (:'shop', 'telegram', '{}', 110, 112, now() - interval '1 minute');
set session_replication_role = origin;
set role anon;
-- No currency setting: riyals, as before (21: 122.3737 × 3.75 = 458.90).
select pg_temp.check(public.show_page('P5W8NA') ->> 'currency' = 'SAR' and public.show_page('P5W8NA') -> 'gold' -> '21' = '[458.90, 458.90]'::jsonb
  and (public.show_page('P5W8NA') ->> 'ounce')::numeric = 4350 and public.show_page('P5W8NA') -> 'history' = jsonb_build_array(jsonb_build_array(public.show_page('P5W8NA') -> 'history' -> 0 -> 0, 458.90))
  and public.show_page('P5W8NA') -> 'fx' is null, 'riyals: the world price, its ounce and its history');
reset role;
insert into public.shop_settings (shop_id, key, value) values (:'shop', 'display_currency', '"SYP"');
set role anon;
-- Lira: 21 from the authority, 24 = 102.4 × 112 (the dollar on the sell side).
select pg_temp.check(public.show_page('P5W8NA') - 'at' - 'shop' - 'history' = '{"kind": "prices", "dark": true, "design": "", "currency": "SYP", "ounce": 3185.00, "fx": [110, 112], "gold": {"24": [11312.00, 11468.80], "21": [16350.00, 16650.00]}}'::jsonb
  and public.show_page('P5W8NA') ->> 'at' is not null, 'lira: the authority''s grams, else the dollar gram × the dollar');
select pg_temp.check(jsonb_array_length(public.show_page('P5W8NA') -> 'history') = 2 and public.show_page('P5W8NA') -> 'history' -> 0 -> 1 = '10640.00'::jsonb
  and public.show_page('P5W8NA') -> 'history' -> 1 -> 1 = '16650.00'::jsonb, 'its history in lira, oldest first, Syrian rows only');
reset role;
insert into public.shop_settings (shop_id, key, value) values (:'shop', 'conv_side', '"buy"'), (:'shop', 'manual_fx', '{"buy": 100, "sell": 105}'), (:'shop', 'manual_gold', '{"22": {"usd_buy": 80, "usd_sell": 85}}');
set role anon;
select pg_temp.check(public.show_page('P5W8NA') -> 'fx' = '[100, 105]'::jsonb and public.show_page('P5W8NA') -> 'gold' -> '22' = '[8000.00, 8500.00]'::jsonb
  and public.show_page('P5W8NA') -> 'gold' -> '24' = '[10100.00, 10240.00]'::jsonb and public.show_page('P5W8NA') ->> 'at' is null, 'a typed dollar and gram win, on the side the shop chose');
reset role;
select pg_temp.check(public.server_version() = 198, 'server version');
select 'ALL OK';
