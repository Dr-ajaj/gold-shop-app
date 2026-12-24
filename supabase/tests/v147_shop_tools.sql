-- Scenario test for 20261216000000_v147_shop_tools.sql (run with supabase/tests/run.sh).
-- Tool tables: owner / manager only, and only while the shop's tool is open
-- (shop_orders: 'custom_orders' for kind custom, 'repairs' for kind repair);
-- staff and other shops see nothing. «شو الجديد»: hidden while show = false,
-- shop override on / off wins, audience 'admins' hides it from staff, the
-- hub RPCs are developer only. Running the migration twice is harmless.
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

-- the migration again: must run twice without error and change nothing
\ir ../migrations/20261216000000_v147_shop_tools.sql
select pg_temp.check((select count(*) = 1 from public.whats_new), 'run twice: one seed row');
select pg_temp.check((select not show and video_url is null and build = 33 and audience = 'admins' from public.whats_new where version = '1.3.19'), 'seed starts off');
select pg_temp.check((select bool_and(not released) from public.features where key not in ('auto_prices', 'settings_tools', 'staff_confirm', 'pma_prices', 'display_pieces', 'sale_drafts', 'piece_barcode', 'photo_webp')), 'no tool released');

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b1','manager@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e1','owner2@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
insert into public.shops (name_ar, customer_no) values ('محل تاني', 2) returning id as shop2 \gset
set session_replication_role = replica; -- fixture rows without the member guards
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'manager@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop2', 'owner2@x.com', 'owner', '00000000-0000-0000-0000-0000000000e1', true);
set session_replication_role = origin;

-- ---------- scrap: closed (not released) → owner refused ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($q$insert into public.scrap_purchases (id, shop_id, date, karat, gold_price, discount_mode, discount, price, weight, total, note)
  values ('20000000-0000-0000-0000-000000000001', %L, '2026-12-15', 21, 100, 'gram', 2, 98, 10, 980, '')$q$, :'shop'), '42501');
select pg_temp.reset();

-- developer releases it (test database only) and opens it for shop 1
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature_released('scrap', true) is not null, 'scrap released (test db only)');
select pg_temp.check(public.admin_set_feature(:'shop', 'scrap', 'on') is not null, 'scrap opened for shop 1');
select pg_temp.reset();

-- owner inserts (upsert by id, like the app), manager edits
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
insert into public.scrap_purchases (id, shop_id, date, karat, gold_price, discount_mode, discount, price, weight, total, note)
  values ('20000000-0000-0000-0000-000000000001', :'shop', '2026-12-15', 21, 100, 'gram', 2, 98, 10, 980, '')
  on conflict (id) do update set weight = excluded.weight, total = excluded.total;
select pg_temp.check((select count(*) = 1 from public.scrap_purchases), 'owner sees his scrap');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
insert into public.scrap_purchases (id, shop_id, date, karat, gold_price, discount_mode, discount, price, weight, total, note)
  values ('20000000-0000-0000-0000-000000000001', :'shop', '2026-12-15', 21, 100, 'gram', 2, 98, 12, 1176, '')
  on conflict (id) do update set weight = excluded.weight, total = excluded.total;
update public.scrap_purchases set deleted_at = now() where id = '20000000-0000-0000-0000-000000000001';
select pg_temp.reset();
select pg_temp.check((select weight = 12 and total = 1176 and deleted_at is not null and created_by = '00000000-0000-0000-0000-0000000000a1'
  and updated_by = '00000000-0000-0000-0000-0000000000b1' and updated_at is not null
  from public.scrap_purchases where id = '20000000-0000-0000-0000-000000000001'), 'manager edit + soft delete stamped');
select pg_temp.check((select count(*) = 3 from public.activity_log where entity = 'scrap_purchases'), 'activity logged (add, edit, delete)');
select pg_temp.check(exists (select 1 from public.activity_log where entity = 'scrap_purchases' and action = 'delete'
  and (details ->> 'soft')::boolean), 'soft delete logged as delete');

-- staff (sales) can't read or write; bad discount mode is refused
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check((select count(*) = 0 from public.scrap_purchases), 'staff sees no scrap');
select pg_temp.expect_err(format($q$insert into public.scrap_purchases (shop_id, karat, weight) values (%L, 21, 1)$q$, :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($q$insert into public.scrap_purchases (shop_id, karat, discount_mode) values (%L, 21, 'x')$q$, :'shop'), '23514');
select pg_temp.reset();

-- other shop's owner: reads nothing of shop 1, can't write into it
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1','10000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 0 from public.scrap_purchases), 'other shop reads nothing');
select pg_temp.expect_err(format($q$insert into public.scrap_purchases (shop_id, karat) values (%L, 21)$q$, :'shop'), '42501');
-- and scrap is not open for shop 2 itself
select pg_temp.expect_err(format($q$insert into public.scrap_purchases (shop_id, karat) values (%L, 21)$q$, :'shop2'), '42501');
select pg_temp.reset();

-- closed again for shop 1: rows hidden, writes refused, data kept
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'scrap', 'off') is not null, 'scrap closed for shop 1');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 0 from public.scrap_purchases), 'closed: owner sees nothing');
update public.scrap_purchases set note = 'x';
select pg_temp.expect_err(format($q$insert into public.scrap_purchases (shop_id, karat) values (%L, 21)$q$, :'shop'), '42501');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 and bool_and(note = '') from public.scrap_purchases), 'closed: data kept, not changed');

-- ---------- shop_orders: kind → switch ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature_released('custom_orders', true) is not null
    and public.admin_set_feature_released('repairs', true) is not null
    and public.admin_set_feature_released('workshop', true) is not null, 'orders + workshop released (test db only)');
select pg_temp.check(public.admin_set_feature(:'shop', 'custom_orders', 'on') is not null, 'custom orders opened');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
insert into public.shop_orders (id, shop_id, kind, date, title, weight, problem, deposit, price, due_date, status, note)
  values ('30000000-0000-0000-0000-000000000001', :'shop', 'custom', '2026-12-15', 'خاتم', 5, '', 50, 300, '2026-12-20', 'new', '');
select pg_temp.expect_err(format($q$insert into public.shop_orders (shop_id, kind, title) values (%L, 'repair', 'سلسال')$q$, :'shop'), '42501');
-- a custom order can't be turned into a repair while repairs are closed
select pg_temp.expect_err($q$update public.shop_orders set kind = 'repair' where id = '30000000-0000-0000-0000-000000000001'$q$, '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'repairs', 'on') is not null, 'repairs opened');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
insert into public.shop_orders (id, shop_id, kind, title, status) values ('30000000-0000-0000-0000-000000000002', :'shop', 'repair', 'سلسال', 'workshop');
select pg_temp.check((select count(*) = 2 from public.shop_orders), 'owner sees both kinds');
select pg_temp.expect_err(format($q$insert into public.shop_orders (shop_id, kind, title, status) values (%L, 'repair', 'x', 'lost')$q$, :'shop'), '23514');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'custom_orders', 'off') is not null, 'custom orders closed');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 1 and bool_and(kind = 'repair') from public.shop_orders), 'custom closed: only repairs visible');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check((select count(*) = 0 from public.shop_orders), 'staff sees no orders');
select pg_temp.reset();

-- ---------- workshops + moves ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($q$insert into public.workshops (shop_id, name) values (%L, 'ورشة')$q$, :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'workshop', 'on') is not null, 'workshop opened');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
insert into public.workshops (id, shop_id, name, number, phone, note) values ('40000000-0000-0000-0000-000000000001', :'shop', 'ورشة أبو علي', null, null, '');
insert into public.workshop_moves (id, shop_id, workshop_id, date, kind, karat, weight, loss, wage, amount, note)
  values ('40000000-0000-0000-0000-000000000002', :'shop', '40000000-0000-0000-0000-000000000001', '2026-12-15', 'out', 21, 50, 0, 0, 0, ''),
         ('40000000-0000-0000-0000-000000000003', :'shop', '40000000-0000-0000-0000-000000000001', '2026-12-15', 'pay', null, 0, 0, 0, 20, '');
select pg_temp.check((select count(*) = 1 from public.workshops) and (select count(*) = 2 from public.workshop_moves), 'manager writes workshop + moves');
select pg_temp.expect_err(format($q$insert into public.workshop_moves (shop_id, workshop_id, kind) values (%L, gen_random_uuid(), 'gift')$q$, :'shop'), '23514');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check((select count(*) = 0 from public.workshops) and (select count(*) = 0 from public.workshop_moves), 'staff sees no workshop');
select pg_temp.reset();

-- minimum build gate applies to the tool tables too
insert into public.app_config (key, value) values ('min_build', '999'::jsonb)
  on conflict (key) do update set value = excluded.value;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($q$insert into public.workshops (shop_id, name) values (%L, 'ورشة')$q$, :'shop'), 'GS426');
select pg_temp.reset();
update public.app_config set value = '0'::jsonb where key = 'min_build';

-- ---------- شو الجديد ----------
-- not signed in
select pg_temp.expect_err('select public.my_whats_new()', '42501');
-- show = false: nobody gets it
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_whats_new() = '{"items": []}'::jsonb, 'off: owner gets nothing');
-- the tables are not readable directly
select pg_temp.expect_err('select * from public.whats_new', '42501');
select pg_temp.expect_err('select * from public.shop_whats_new', '42501');
-- hub RPCs refuse a shop owner
select pg_temp.expect_err($q$select public.admin_whats_new(null)$q$, '42501');
select pg_temp.expect_err($q$select public.admin_upsert_whats_new('1.3.20', 34, 'x')$q$, '42501');
select pg_temp.expect_err($q$select public.admin_set_whats_new_show('1.3.19', true)$q$, '42501');
select pg_temp.expect_err(format($q$select public.admin_set_shop_whats_new(%L, '1.3.19', 'on')$q$, :'shop'), '42501');
select pg_temp.reset();
set role anon;
select pg_temp.expect_err('select public.my_whats_new()', '42501');
select pg_temp.expect_err($q$select public.admin_set_whats_new_show('1.3.19', true)$q$, '42501');
select pg_temp.reset();

-- developer turns it on (audience admins)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_set_whats_new_show('1.3.19', true) ->> 'show')::boolean, 'developer turns it on');
select pg_temp.expect_err($q$select public.admin_set_whats_new_show('9.9.9', true)$q$, '22023');
select pg_temp.check(jsonb_array_length(public.my_whats_new() -> 'items') = 1, 'developer (not a member) sees it');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_whats_new() -> 'items' -> 0 = '{"version":"1.3.19","build":33,"title_ar":"أدوات جديدة: الكسر والورشة والتفصيل والتصليح وتنبيه السعر","video_url":null}'::jsonb, 'owner gets the item');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1','10000000-0000-0000-0000-0000000000b1');
select pg_temp.check(jsonb_array_length(public.my_whats_new() -> 'items') = 1, 'manager gets it');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check(public.my_whats_new() = '{"items": []}'::jsonb, 'audience admins: staff gets nothing');
select pg_temp.reset();

-- shop 1 override off: hidden there, still shown in shop 2
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((select bool_and(i ->> 'state' = 'off' and not (i ->> 'effective')::boolean and (i ->> 'show')::boolean)
  from jsonb_array_elements(public.admin_set_shop_whats_new(:'shop', '1.3.19', 'off') -> 'items') i), 'override off listed');
select pg_temp.expect_err(format($q$select public.admin_set_shop_whats_new(%L, '1.3.19', 'maybe')$q$, :'shop'), '22023');
select pg_temp.expect_err(format($q$select public.admin_set_shop_whats_new(%L, '0.0.1', 'on')$q$, :'shop'), '22023');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(public.my_whats_new() = '{"items": []}'::jsonb, 'override off hides it in shop 1');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1','10000000-0000-0000-0000-0000000000e1');
select pg_temp.check(jsonb_array_length(public.my_whats_new() -> 'items') = 1, 'shop 2 still gets it');
select pg_temp.reset();

-- update switched off, shop 1 override on: only shop 1 gets it
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(not (public.admin_set_whats_new_show('1.3.19', false) ->> 'show')::boolean, 'switched off');
select pg_temp.check((public.admin_set_shop_whats_new(:'shop', '1.3.19', 'on') -> 'items' -> 0 ->> 'effective')::boolean, 'override on listed');
select pg_temp.reset();
select pg_temp.check((select updated_by = 'dev@example.com' and state = 'on' from public.shop_whats_new where shop_id = :'shop'), 'override stamped');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check(jsonb_array_length(public.my_whats_new() -> 'items') = 1, 'override on shows it in shop 1');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1','10000000-0000-0000-0000-0000000000e1');
select pg_temp.check(public.my_whats_new() = '{"items": []}'::jsonb, 'shop 2 follows the switch (off)');
select pg_temp.reset();

-- audience all: staff of shop 1 gets it too; auto removes the override
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_upsert_whats_new('1.3.19', 33, 'أدوات جديدة: الكسر والورشة والتفصيل والتصليح وتنبيه السعر',
  'https://example.com/v.mp4', 'all') ->> 'audience') = 'all', 'audience all');
select pg_temp.expect_err($q$select public.admin_upsert_whats_new('1.3.20', 34, 'x', 'http://bad', 'all')$q$, '22023');
select pg_temp.expect_err($q$select public.admin_upsert_whats_new('1.3.20', 34, 'x', null, 'everyone')$q$, '22023');
select pg_temp.expect_err($q$select public.admin_upsert_whats_new('v2', 34, 'x')$q$, '22023');
-- a new update starts off and comes first in the list
select pg_temp.check(not (public.admin_upsert_whats_new('1.3.20', 34, 'تحديث تاني') ->> 'show')::boolean, 'new update starts off');
select pg_temp.check(public.admin_whats_new(:'shop') -> 'items' -> 0 ->> 'version' = '1.3.20', 'newest build first');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check(public.my_whats_new() -> 'items' -> 0 ->> 'video_url' = 'https://example.com/v.mp4'
  and jsonb_array_length(public.my_whats_new() -> 'items') = 1, 'audience all: staff gets it, with the video');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_set_shop_whats_new(:'shop', '1.3.19', 'auto') -> 'items' -> 1 ->> 'state') = 'auto', 'auto removes the override');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from public.shop_whats_new), 'no override left');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check(public.my_whats_new() = '{"items": []}'::jsonb, 'auto: follows the switch (off)');
select pg_temp.reset();

-- storage reset covers the tool tables
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((public.storage_reset(:'shop', 'RESET') ->> 'total')::int > 0, 'reset ran');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.scrap_purchases) + (select count(*) from public.shop_orders)
  + (select count(*) from public.workshops) + (select count(*) from public.workshop_moves) = 0, 'reset emptied the tool tables');
select 'ALL OK';
