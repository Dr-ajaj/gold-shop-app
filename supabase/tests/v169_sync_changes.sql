-- Scenario test for v169_sync_changes (run with supabase/tests/run.sh).
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'role', 'authenticated')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin perform set_config('role', 'postgres', false); perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;
\set owner 00000000-0000-0000-0000-0000000000a1
\set sales 00000000-0000-0000-0000-0000000000c1
\set out 00000000-0000-0000-0000-0000000000e1
\set s1 10000000-0000-0000-0000-000000000001
\set s2 10000000-0000-0000-0000-000000000002
insert into auth.users (id, email, email_confirmed_at) values (:'owner','owner@x.com', now()), (:'sales','sales@x.com', now()), (:'out','out@x.com', now());
select id as shop from public.shops order by customer_no limit 1 \gset
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
set session_replication_role = replica;
update public.members set user_id = :'owner' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values (:'shop', 'sales@x.com', 'sales', :'sales', true);
set session_replication_role = origin;

select pg_temp.as_user(:'owner');
select public.sync_changes(:'shop') as j \gset
select pg_temp.check((:'j'::jsonb->>'full')::boolean, 'first call: read everything');
select (:'j'::jsonb->>'rev') as r0 \gset
select pg_temp.check(public.sync_changes(:'shop', :r0)->'ids' = '{}' and not (public.sync_changes(:'shop', :r0)->>'full')::boolean, 'nothing changed: nothing to read');

begin;
insert into public.sales (id, shop_id, date, karat, price, weight, received_usd) values (:'s1', :'shop', current_date, 21, 100, 2, 200), (:'s2', :'shop', current_date, 21, 100, 2, 200);
insert into public.sale_payments (shop_id, sale_id, method, currency, amount) values (:'shop', :'s1', 'cash', 'USD', 200);
commit;
select public.sync_changes(:'shop', :r0) as j \gset
select pg_temp.check((:'j'::jsonb->>'rev')::bigint = :r0 + 1, 'one transaction = one step');
select pg_temp.check(jsonb_array_length(:'j'::jsonb->'ids'->'sales') = 2 and (select count(*) from jsonb_object_keys(:'j'::jsonb->'ids')) = 1, 'both sales listed, payment under its sale');
select (:'j'::jsonb->>'rev') as r1 \gset

update public.sale_payments set amount = 190 where sale_id = :'s1';
select pg_temp.check(public.sync_changes(:'shop', :r1)->'ids' = jsonb_build_object('sales', jsonb_build_array(:'s1')), 'only the payment changed: its sale is listed');
select (public.sync_changes(:'shop')->>'rev') as r2 \gset
delete from public.sales where id = :'s2';
select pg_temp.check(public.sync_changes(:'shop', :r2)->'ids'->'sales' ? :'s2', 'a deleted sale is listed');
select (public.sync_changes(:'shop')->>'rev') as r3 \gset
insert into public.shop_settings (shop_id, key, value) values (:'shop', 'x_test', '1') on conflict (shop_id, key) do update set value = excluded.value;
select pg_temp.check(public.sync_changes(:'shop', :r3)->'ids' ? 'shop_settings', 'settings are listed');
select (public.sync_changes(:'shop')->>'rev') as r4 \gset
begin; insert into public.customers (shop_id, name) values (:'shop', 'c'); rollback;
select pg_temp.check((public.sync_changes(:'shop')->>'rev')::bigint = :r4, 'a cancelled write leaves no trace');
select pg_temp.check((public.sync_changes(:'shop', 999999)->>'full')::boolean, 'number from a newer copy: read everything');
insert into public.expenses (shop_id, date, category, amount_usd) select :'shop', current_date, 'x', 1 from generate_series(1, 1200);
select pg_temp.check((public.sync_changes(:'shop', :r4)->>'full')::boolean, 'too many changes: read everything');

select pg_temp.as_user(:'sales');
select pg_temp.check(public.sync_changes(:'shop')->>'scope' like 'sales %', 'staff see their own scope');
select pg_temp.as_user(:'out');
select pg_temp.check(public.sync_changes(:'shop') is null, 'an outsider learns nothing');
select pg_temp.reset();
select pg_temp.check(not has_function_privilege('anon', 'public.sync_changes(uuid, bigint)', 'execute'), 'not for anon');
delete from public.shops where id = :'shop';
select pg_temp.check(not exists (select 1 from private.sync_state where shop_id = :'shop'), 'deleting a shop still works');
\echo ALL OK v169
