-- Scenario test for v204 (run with supabase/tests/run.sh): the message that ends by itself, the shop's karats, the daily cleaning, the dead push tokens.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'session_id', '10000000-0000-0000-0000-000000000001', 'role','authenticated')::text, false);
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

select to_regclass('vault.decrypted_secrets') is null as novault \gset
\if :novault
  \ir stub_extensions.sql
  \ir ../migrations/20270124000000_v186_hub_staff.sql
  \ir ../migrations/20270211000000_v204_hub_controls.sql
\endif
-- made by migrations that the plain runner skips (they need http and pg_net)
create table if not exists public.price_fetch_log (shop_id uuid, at timestamptz);
create table if not exists public.push_tokens (token text primary key, shop_id uuid);
do $$ begin alter table public.price_fetch_log alter column mode drop not null, alter column gold_status drop not null, alter column fx_status drop not null; exception when undefined_column then null; end $$;
create table net._http_response (id bigint, status_code int, content_type text, headers jsonb, content text, timed_out boolean, error_msg text, created timestamptz not null default now());
-- twice on the same server
\ir ../migrations/20270211000000_v204_hub_controls.sql
select pg_temp.check((select count(*) = 1 from pg_proc where proname = 'admin_set_owner_message' and pronamespace = 'public'::regnamespace), 'one form of the message only');
select pg_temp.check((select count(*) = 2 from cron.job where jobname in ('hub-clean-daily', 'push-dead-tokens-hourly')), 'the two jobs, once each');

\set u_owner '00000000-0000-0000-0000-0000000000a1'
\set u_dev '00000000-0000-0000-0000-0000000000d1'
insert into auth.users (id, email, email_confirmed_at) values (:'u_owner', 'owner@x.com', now()), (:'u_dev', 'dev@x.com', now());
insert into auth.sessions (id, user_id) values ('10000000-0000-0000-0000-000000000001', :'u_owner');
insert into public.developers (email) values ('dev@x.com') on conflict do nothing;
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = :'u_owner' where email = 'owner@x.com';
update public.shops set license_type = 'permanent', license_until = null, license_active = true, license_paused = false where id = :'shop';
delete from public.shop_feature_limits;
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'display_pieces', 'on') on conflict (shop_id, feature) do update set state = 'on';
update public.features set released = true where key = 'display_pieces';
set session_replication_role = origin;

-- Nobody but the developer.
select pg_temp.as_user(:'u_owner');
select pg_temp.expect_err(format('select public.admin_set_owner_message(%L, ''x'', 5)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.admin_karats(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.admin_set_karats(%L, null)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.admin_auto_clean(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.admin_set_auto_clean(%L, true)', :'shop'), '42501');
select pg_temp.expect_err('select private.storage_clean_daily()', '42501');
select pg_temp.expect_err('select private.push_dead_tokens()', '42501');
select pg_temp.expect_err('select * from private.hub_controls', '42501');
set role anon;
select pg_temp.expect_err(format('select public.admin_karats(%L)', :'shop'), '42501');

-- 1. The message.
select pg_temp.as_user(:'u_dev');
select pg_temp.check(public.admin_set_owner_message(p_shop => :'shop', p_message => 'دائمة') @> '{"owner_message": "دائمة", "owner_message_until": null}', 'two arguments, no end, as before');
select pg_temp.check((public.admin_set_owner_message(:'shop', 'ساعة', 60) ->> 'owner_message_until')::timestamptz = now() + interval '1 hour', 'an hour');
select pg_temp.check(public.admin_shops() -> 0 ->> 'owner_message' = 'ساعة' and public.admin_shops() -> 0 ->> 'created_at' is not null, 'the overview shows it, and when the shop was made');
select pg_temp.expect_err(format('select public.admin_set_owner_message(%L, ''x'', 0)', :'shop'), '22023');
select pg_temp.as_user(:'u_owner');
select pg_temp.check(public.access_status() -> 'license' ->> 'owner_message' = 'ساعة' and public.access_status() -> 'license' ->> 'created_at' is null, 'the owner reads it');
select pg_temp.reset();
update private.hub_controls set message_until = now() - interval '1 second';
select pg_temp.as_user(:'u_owner');
select pg_temp.check(public.access_status() -> 'license' @> '{"owner_message": null, "owner_message_until": null}', 'ended: the owner reads nothing');
select pg_temp.as_user(:'u_dev');
select pg_temp.check(public.admin_shops() -> 0 -> 'owner_message' = 'null'::jsonb, 'nor does the overview');
select pg_temp.check(public.admin_set_owner_message(:'shop', 'جديدة') ->> 'owner_message' = 'جديدة', 'a new one shows again');
select pg_temp.check(public.admin_set_owner_message(:'shop', ' ', 60) @> '{"owner_message": null, "owner_message_until": null}', 'cleared');

-- 2. Karats.
select pg_temp.check(public.admin_karats(:'shop') = '{"mode": "auto", "enabled": [21,18,24,22,14], "plan_count": null, "all": [24,22,21,18,14]}', 'no count = all five');
select public.admin_set_feature_limits(:'shop', 'shop_limits', null, '{"karats": 3}') is not null as x \gset
select pg_temp.check(public.admin_karats(:'shop') = '{"mode": "auto", "enabled": [21,18,24], "plan_count": 3, "all": [24,22,21,18,14]}', 'three by the package');
select pg_temp.expect_err(format('select public.admin_set_karats(%L, ''{}'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.admin_set_karats(%L, ''{21,25}'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.admin_set_karats(%L, ''{21,null}'')', :'shop'), '22023');
create or replace function pg_temp.sell(p_shop uuid, p_n int, p_karat int) returns void language sql as $$
  insert into public.sales (id, shop_id, date, karat, price, weight, created_by)
  values (('60000000-0000-0000-0000-' || lpad(p_n::text, 12, '0'))::uuid, p_shop, current_date, p_karat, 100, 1, (select auth.uid())) $$;
select pg_temp.as_user(:'u_owner');
select pg_temp.check(public.my_features() -> 'karats_enabled' = '[21, 18, 24]', 'the app is told');
select pg_temp.sell(:'shop', 1, 24);
select pg_temp.expect_err(format('select pg_temp.sell(%L, 2, 22)', :'shop'), 'P0001');
select pg_temp.expect_err(format('insert into public.display_pieces (shop_id, name, category, karat, weight) values (%L, ''x'', ''rings'', 22, 1)', :'shop'), 'P0001');
select pg_temp.as_user(:'u_dev');
select pg_temp.check(public.admin_set_karats(:'shop', '{9,21,21,18}') = '{"mode": "manual", "enabled": [21,18,9], "plan_count": 3, "all": [24,22,21,18,14,9]}', 'by hand, one of them added');
select pg_temp.as_user(:'u_owner');
select pg_temp.sell(:'shop', 3, 9);
select pg_temp.expect_err(format('select pg_temp.sell(%L, 4, 24)', :'shop'), 'P0001');
update public.sales set price = 120 where id = '60000000-0000-0000-0000-000000000001';
select pg_temp.check((select price = 120 from public.sales where karat = 24), 'an old sale of a closed karat is still edited');
select pg_temp.expect_err('update public.sales set karat = 14 where karat = 9', 'P0001');
insert into public.purchases (shop_id, date, karat, price, weight, total) values (:'shop', current_date, 14, 50, 1, 50);
select pg_temp.check((select count(*) = 1 from public.purchases where karat = 14), 'old gold of any karat is bought');
select pg_temp.as_user(:'u_dev');
select pg_temp.check(public.admin_set_karats(:'shop') ->> 'mode' = 'auto', 'back to the package');

-- 3. Cleaning every day.
select pg_temp.check(public.admin_auto_clean(:'shop') = '{"on": false, "keep_days": 30, "what": ["prices","logins","jobs"], "last_run": null, "last_rows": null}', 'off at first');
select pg_temp.expect_err(format('select public.admin_set_auto_clean(%L, true, 30, ''{sales}'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.admin_set_auto_clean(%L, true, 0)', :'shop'), '22023');
select pg_temp.reset();
select set_config('request.jwt.claims', '', false) is not null as x \gset
insert into public.price_fetch_log (shop_id, at) values (:'shop', now() - interval '40 days'), (:'shop', now() - interval '20 days');
select count(*) as sales from public.sales \gset
select private.storage_clean_daily();
select pg_temp.check((select count(*) = 2 from public.price_fetch_log), 'off: nothing is cleaned');
select pg_temp.as_user(:'u_dev');
select pg_temp.check(public.admin_set_auto_clean(:'shop', true) @> '{"on": true, "keep_days": 30}', 'on');
select pg_temp.reset();
select private.storage_clean_daily();
select pg_temp.check((select count(*) = 1 from public.price_fetch_log) and (select count(*) = :sales from public.sales), 'only the old line goes');
select private.storage_clean_daily();
select pg_temp.check((select count(*) = 1 from public.activity_log where entity = 'storage_prune'), 'a run with nothing to clean leaves no line');
select pg_temp.as_user(:'u_dev');
select pg_temp.check((public.admin_auto_clean(:'shop') ->> 'last_rows')::int = 0 and public.admin_auto_clean(:'shop') ->> 'last_run' is not null, 'last run is told');
select pg_temp.check((public.storage_clean(:'shop', 0, '{prices}') ->> 'price_fetch_log')::int = 1, 'the button works as before');
select pg_temp.reset();

-- 5. Dead tokens.
insert into public.push_tokens (token, shop_id) values (repeat('a', 30), :'shop'), (repeat('b', 30), :'shop'), (repeat('c', 30), :'shop');
insert into net._http_response (status_code, content) values
  (200, format('{"sent":1,"failed":1,"dead":[%s]}', to_json(repeat('a', 30)))), (200, '{"sent":1,"failed":0,"dead":[]}'), (200, '{"ok":true}'),
  (200, '{"dead": cut'), (200, format('{"dead":%s}', to_json(repeat('b', 30)))), (500, format('{"dead":[%s]}', to_json(repeat('c', 30)))), (null, null);
select pg_temp.check(private.push_dead_tokens() = 1, 'one dead token');
select pg_temp.check((select count(*) = 2 and bool_and(token not like 'a%') from public.push_tokens), 'only the token named in a list goes');

-- The hub's staff.
create or replace function pg_temp.call(p_keys text[], p_do text, p_args jsonb) returns jsonb language plpgsql as $$
declare t text := json_build_object('email', 'help@hub.com', 'keys', p_keys, 'ro', false, 'exp', extract(epoch from now())::bigint + 600)::text;
begin return public.staff_call(t, encode(extensions.hmac(t, repeat('k', 64), 'sha256'), 'hex'), p_do, p_args); end $$;
select vault.create_secret(repeat('k', 64), 'hub_staff_secret') is not null as x \gset
select pg_temp.check(pg_temp.call('{tools.package}', 'admin_set_karats', jsonb_build_object('p_shop', :'shop', 'p_karats', '[21,10]'::jsonb)) -> 'enabled' = '[21, 10]', 'a list of numbers arrives');
select pg_temp.check(pg_temp.call('{tools.package}', 'admin_set_karats', jsonb_build_object('p_shop', :'shop', 'p_karats', null)) ->> 'mode' = 'auto', 'and no list');
select pg_temp.check(pg_temp.call('{shop.message}', 'admin_set_owner_message', jsonb_build_object('p_shop', :'shop', 'p_message', 'يوم', 'p_minutes', 1440)) ->> 'owner_message_until' is not null, 'a message for a day');
select pg_temp.expect_err(format('select pg_temp.call(''{care.servers}'', ''admin_set_auto_clean'', ''{"p_shop": "%s", "p_on": false}'')', :'shop'), '42501');
select pg_temp.check(public.server_version() = 204, 'v204');
select 'ALL OK';
