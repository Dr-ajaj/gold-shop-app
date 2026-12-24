-- Scenario test for 20261229000000_v160_saudi_base.sql (run with supabase/tests/run.sh).
-- Saudi payments are saved; pieces and drafts follow the roles, the switches
-- and the shop; a sold piece comes back with a deleted / returned sale.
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


-- the photo bucket needs Supabase's storage schema: just enough of it here
create schema storage;
create table storage.buckets (id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]);
create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
alter table storage.objects enable row level security;
grant usage on schema storage to authenticated;
grant all on storage.objects to authenticated;
-- the migration again: must run twice without error
\ir ../migrations/20261229000000_v160_saudi_base.sql
\ir ../migrations/20261229000000_v160_saudi_base.sql
select pg_temp.check((select not public from storage.buckets where id = 'pieces'), 'photo bucket is private');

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

-- ---------- closed for the shop: nothing goes in ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err(format($q$insert into public.display_pieces (shop_id, name, category, karat, weight) values (%L, 'خاتم', 'rings', 21, 3)$q$, :'shop'), '42501');
select pg_temp.expect_err(format($q$insert into public.sale_drafts (shop_id, data) values (%L, '{}')$q$, :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check(public.admin_set_feature(:'shop', 'display_pieces', 'on') is not null, 'pieces opened');
select pg_temp.check(public.admin_set_feature(:'shop', 'sale_drafts', 'on') is not null, 'drafts opened');
select pg_temp.reset();

-- ---------- Saudi payments ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
insert into public.sales (id, shop_id, karat, price, weight, received_usd) values ('30000000-0000-0000-0000-000000000001', :'shop', 21, 100, 5, 550);
insert into public.sale_payments (shop_id, sale_id, method, currency, amount, rate)
  select :'shop', '30000000-0000-0000-0000-000000000001', m, c, 10, 3.75
  from unnest(array['cash','mada','visa','mastercard','amex','tamara','tabby','shamcash','card']) m, unnest(array['USD','SYP','SAR','EUR']) c;
select pg_temp.check((select count(*) = 36 from public.sale_payments), 'every Saudi method and currency is saved');
select pg_temp.expect_err(format($q$insert into public.sale_payments (shop_id, sale_id, method, currency, amount) values (%L, '30000000-0000-0000-0000-000000000001', 'bitcoin', 'SAR', 1)$q$, :'shop'), '23514');
insert into public.customers (id, shop_id, name) values ('40000000-0000-0000-0000-000000000001', :'shop', 'أبو فهد');
insert into public.debt_payments (shop_id, customer_id, amount_usd, amount, method, currency, rate) values (:'shop', '40000000-0000-0000-0000-000000000001', 100, 375, 'mada', 'SAR', 3.75);
select pg_temp.check((select count(*) = 1 from public.debt_payments), 'debt paid by mada in riyal');
insert into public.price_snapshots (shop_id, source, gold) select :'shop', 'world', '{}'::jsonb;

-- ---------- pieces ----------
insert into public.display_pieces (id, shop_id, number, name, category, karat, weight, making_usd) values
  ('50000000-0000-0000-0000-000000000001', :'shop', 1001, 'خاتم', 'rings', 21, 3.2, 4),
  ('50000000-0000-0000-0000-000000000002', :'shop', 1001, 'سوار', 'bracelets', 21, 12, 4),
  ('50000000-0000-0000-0000-000000000003', :'shop', 0, 'عقد', 'necklaces', 18, 9, 4);
select pg_temp.check((select array_agg(number order by id) = array[1001, 1002, 1003] from public.display_pieces), 'a taken label number moves to the next free one');
-- an edit sent from an old copy keeps the server's number
insert into public.display_pieces (id, shop_id, number, name, category, karat, weight, making_usd) values
  ('50000000-0000-0000-0000-000000000002', :'shop', 1001, 'سوار مبروم', 'bracelets', 21, 12.5, 4)
  on conflict (id) do update set number = excluded.number, name = excluded.name, weight = excluded.weight;
select pg_temp.check((select number = 1002 and name = 'سوار مبروم' and weight = 12.5 from public.display_pieces where id = '50000000-0000-0000-0000-000000000002'), 'edit keeps the number');
insert into storage.objects (bucket_id, name) values ('pieces', :'shop' || '/50000000-0000-0000-0000-000000000001/a.jpg');
select pg_temp.expect_err(format($q$insert into storage.objects (bucket_id, name) values ('pieces', %L)$q$, :'shop2' || '/x/a.jpg'), '42501');
select pg_temp.expect_err($q$insert into storage.objects (bucket_id, name) values ('pieces', 'loose.jpg')$q$, '42501');
select pg_temp.reset();

-- staff: read, sell, never edit
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.check((select count(*) = 3 from public.display_pieces), 'staff see the pieces');
select pg_temp.check((select count(*) = 1 from storage.objects), 'staff see the photo');
select pg_temp.expect_err(format($q$insert into public.display_pieces (shop_id, name, category, karat, weight) values (%L, 'x', 'rings', 21, 3)$q$, :'shop'), '42501');
select pg_temp.expect_err(format($q$insert into storage.objects (bucket_id, name) values ('pieces', %L)$q$, :'shop' || '/x/a.jpg'), '42501');
update public.display_pieces set weight = 1;
insert into public.sales (id, shop_id, karat, price, weight, received_usd) values ('30000000-0000-0000-0000-000000000002', :'shop', 21, 100, 3.2, 350);
select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002');
select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002');
select pg_temp.expect_err($q$select public.mark_piece_sold('50000000-0000-0000-0000-000000000002', '30000000-0000-0000-0000-000000000001')$q$, '42501');
select pg_temp.reset();
select pg_temp.check((select weight = 3.2 and sale_id = '30000000-0000-0000-0000-000000000002' from public.display_pieces where id = '50000000-0000-0000-0000-000000000001'), 'staff sold it and changed nothing else');

-- the same piece cannot be sold twice; an owner's edit does not bring it back
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($q$select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001')$q$, '23505');
update public.display_pieces set sale_id = null, name = 'خاتم ناعم' where id = '50000000-0000-0000-0000-000000000001';
select pg_temp.check((select sale_id is not null and name = 'خاتم ناعم' from public.display_pieces where id = '50000000-0000-0000-0000-000000000001'), 'an edit does not put a sold piece back');
update public.display_pieces set sale_id = '30000000-0000-0000-0000-000000000001' where id = '50000000-0000-0000-0000-000000000003';
select pg_temp.check((select sale_id is null from public.display_pieces where id = '50000000-0000-0000-0000-000000000003'), 'an edit does not sell a piece');
-- returned sale → back on display; then it can be sold again
update public.sales set returned_at = now() where id = '30000000-0000-0000-0000-000000000002';
select pg_temp.check((select sale_id is null from public.display_pieces where id = '50000000-0000-0000-0000-000000000001'), 'returned sale puts the piece back');
select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000001');
update public.sales set deleted_at = now() where id = '30000000-0000-0000-0000-000000000001';
select pg_temp.check((select sale_id is null from public.display_pieces where id = '50000000-0000-0000-0000-000000000001'), 'deleted sale puts the piece back');
select pg_temp.reset();
select pg_temp.check((select count(*) > 0 from public.activity_log where entity = 'display_pieces'), 'pieces are in the change log');

-- another shop and a viewer
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1','10000000-0000-0000-0000-0000000000e1');
select pg_temp.check((select count(*) = 0 from public.display_pieces), 'another shop sees no piece');
select pg_temp.check((select count(*) = 0 from storage.objects), 'another shop sees no photo');
select pg_temp.expect_err($q$select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002')$q$, '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1','10000000-0000-0000-0000-0000000000f1');
select pg_temp.expect_err($q$select public.mark_piece_sold('50000000-0000-0000-0000-000000000001', '30000000-0000-0000-0000-000000000002')$q$, '42501');
select pg_temp.reset();

-- ---------- drafts ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
insert into public.sale_drafts (id, shop_id, data) values ('60000000-0000-0000-0000-000000000001', :'shop', '{"note":"خاتم"}');
insert into public.sale_drafts (id, shop_id, data) values ('60000000-0000-0000-0000-000000000001', :'shop', '{"note":"خاتم 2"}') on conflict (id) do update set data = excluded.data;
select pg_temp.check((select data ->> 'note' = 'خاتم 2' from public.sale_drafts), 'staff save and change their draft');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c2','10000000-0000-0000-0000-0000000000c2');
select pg_temp.check((select count(*) = 0 from public.sale_drafts), 'staff do not see each other''s drafts');
delete from public.sale_drafts;
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1','10000000-0000-0000-0000-0000000000f1');
select pg_temp.check((select count(*) = 0 from public.sale_drafts), 'viewer sees no draft');
select pg_temp.expect_err(format($q$insert into public.sale_drafts (shop_id, data) values (%L, '{}')$q$, :'shop'), '42501');
select pg_temp.reset();
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select count(*) = 1 from public.sale_drafts), 'owner sees staff drafts');
select pg_temp.expect_err(format($q$insert into public.sale_drafts (shop_id, data) values (%L, '[]')$q$, :'shop'), '23514');
-- full reset
select pg_temp.check((public.storage_reset(:'shop', 'RESET') ->> 'total')::int > 0, 'reset runs');
select pg_temp.check((select count(*) = 0 from public.display_pieces) and (select count(*) = 0 from public.sale_drafts), 'reset empties both');
select pg_temp.check((public.storage_status(:'shop') ->> 'data_bytes')::bigint > 0, 'status runs');
select pg_temp.reset();
\echo ALL OK
