-- Scenario test for 20270121000000_v183_diamond.sql (run with supabase/tests/run.sh).
-- The diamond tools are closed whatever the older plan says, until the hub opens them.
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

\ir ../migrations/20270121000000_v183_diamond.sql
\ir ../migrations/20270121000000_v183_diamond.sql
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
update public.shops set plan = 'permanent' where id = :'shop';
set session_replication_role = origin;

insert into auth.sessions (id, user_id) values ('10000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a1') on conflict do nothing;
delete from public.shop_features where shop_id = :'shop';

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(not (public.my_features() -> 'open' ?| array['wealth', 'shield', 'expert_eye', 'opportunity', 'vip']) and public.my_features() -> 'known' ?& array['wealth', 'shield', 'expert_eye', 'opportunity', 'vip'], 'closed on the older full plan too');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'wealth', 'on') is not null, 'the hub opens the wealth scale');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_features() -> 'open' ? 'wealth' and not (public.my_features() -> 'open' ? 'shield'), 'only that one opens');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'wealth', 'off') is not null, 'and closes it');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(not (public.my_features() -> 'open' ? 'wealth'), 'closed again');

-- The two tables: the owner alone, and only while the tool is open.
select pg_temp.reset();
insert into public.customers (id, shop_id, name, phone) values ('00000000-0000-0000-0000-00000000cc01', :'shop', 'أم ريان', '0541239876');
-- v143 needs pg_net and Vault: just enough of them here.
create schema if not exists net; create schema if not exists vault;
create table vault.decrypted_secrets (name text, decrypted_secret text);
create table if not exists public.push_tokens (token text primary key, shop_id uuid, user_id uuid);
insert into public.push_tokens (token, shop_id, user_id) values ('tok-owner', :'shop', '00000000-0000-0000-0000-0000000000a1'), ('tok-manager', :'shop', '00000000-0000-0000-0000-0000000000b1');
create table public.sent (body jsonb);
create or replace function net.http_post(url text, body jsonb default '{}', params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds integer default 5000)
returns bigint language sql as $$ insert into public.sent values (body) returning 1::bigint $$;
insert into vault.decrypted_secrets values ('hub_push_url', 'https://hub.example'), ('hub_push_secret', 's'), ('hub_push_shop', 'shop1');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format('insert into public.price_targets (shop_id, karat, down, usd) values (%L, 21, true, 120)', :'shop'), '42501');
select pg_temp.expect_err(format('insert into public.customer_occasions (shop_id, customer_id, kind, month, day) values (%L, ''00000000-0000-0000-0000-00000000cc01'', ''birthday'', 2, 29)', :'shop'), '42501');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'opportunity', 'on') is not null and public.admin_set_feature(:'shop', 'vip', 'on') is not null, 'the hub opens both');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
insert into public.price_targets (id, shop_id, karat, down, usd) values
  ('00000000-0000-0000-0000-0000000000f0', :'shop', 21, true, 122.40),   -- 4350/oz = 122.3737 a gram of 21
  ('00000000-0000-0000-0000-0000000000f2', :'shop', 24, false, 139.86),  -- 139.8557 a gram of 24: just short
  ('00000000-0000-0000-0000-0000000000f3', :'shop', 18, true, 100);
insert into public.customer_occasions (shop_id, customer_id, kind, month, day) values (:'shop', '00000000-0000-0000-0000-00000000cc01', 'birthday', 2, 29);
select pg_temp.check((select count(*) from public.price_targets) = 3 and (select count(*) from public.customer_occasions) = 1, 'the owner writes and reads');
select pg_temp.expect_err(format('insert into public.customer_occasions (shop_id, customer_id, kind, month, day) values (%L, gen_random_uuid(), ''birthday'', 1, 1)', :'shop'), '23503');
select pg_temp.expect_err('select private.price_targets_check(4350)', '42501');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-0000000000b1');
select pg_temp.check((select count(*) from public.price_targets) = 0 and (select count(*) from public.customer_occasions) = 0, 'a manager sees none');
select pg_temp.expect_err(format('insert into public.price_targets (shop_id, karat, down, usd) values (%L, 21, true, 120)', :'shop'), '42501');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', '10000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) from public.price_targets) = 0, 'nor another shop');
select pg_temp.reset();
select pg_temp.check(private.price_targets_check(null) = 0 and private.price_targets_check(3) = 0, 'a broken price reaches nothing');
select pg_temp.check(private.price_targets_check(4350) = 1, 'one target is reached');
select pg_temp.check((select hit_at from public.price_targets where id = '00000000-0000-0000-0000-0000000000f0') is not null, 'the right one');
select pg_temp.check((select body from public.sent) = jsonb_build_object('shop', 'shop1', 'kind', 'notify', 'to', 'shop', 'title', 'تنبيه السعر', 'text', 'انخفض عيار 21 إلى 458.90 ر.س للجرام', 'tokens', '["tok-owner"]'::jsonb), 'only the owner is told, with the price in riyals');
select pg_temp.check(private.price_targets_check(4350) = 0 and (select count(*) from public.sent) = 1, 'and once');
select pg_temp.check(private.price_targets_run() = 0, 'no answer from the price page: nothing happens');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'opportunity', 'off') is not null, 'closed');
select pg_temp.reset();
select pg_temp.check(private.price_targets_check(3000) = 0 and (select count(*) from public.price_targets) = 3, 'a closed tool is quiet and keeps its rows');
delete from public.customers where id = '00000000-0000-0000-0000-00000000cc01';
select pg_temp.check((select count(*) from public.customer_occasions) = 0, 'a deleted customer takes the days along');
select pg_temp.check(private.restore_tables() @> array['customer_occasions', 'price_targets'], 'a copy brings them back');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((public.storage_reset(:'shop', 'RESET') ->> 'total')::int > 0, 'reset');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.price_targets) = 0, 'and empties them');
select pg_temp.check(public.server_version() = 183, 'version');
select pg_temp.reset();
select 'ALL OK';
