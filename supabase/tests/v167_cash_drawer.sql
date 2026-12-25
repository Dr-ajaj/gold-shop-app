-- Scenario test for v167_cash_drawer (run with supabase/tests/run.sh).
\set ON_ERROR_STOP 1
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;
insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now());
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
set session_replication_role = origin;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
set role authenticated;
insert into public.purchases (shop_id, karat, price, weight, total) values (:'shop', 21, 60, 5, 300);  -- an older app
insert into public.expenses (shop_id, category, amount_usd, pay_method, pay_currency, pay_rate) values (:'shop', 'x', 10, 'cash', 'SYP', 115);
select pg_temp.check((select pay_method is null from public.purchases) and (select pay_rate = 115 from public.expenses), 'drawer kept, empty for older apps');
insert into public.cash_closes (id, shop_id, date) values ('55555555-0000-0000-0000-000000000001', :'shop', '2026-12-25'), ('55555555-0000-0000-0000-000000000002', :'shop', '2026-12-24');
insert into public.cash_closes (id, shop_id, date) values ('55555555-0000-0000-0000-000000000003', :'shop', '2026-12-25');
insert into public.cash_closes (id, shop_id, date, counted) values ('55555555-0000-0000-0000-000000000003', :'shop', '2026-12-25', '{"usd_cash":5}')
  on conflict (id) do update set counted = excluded.counted;
select pg_temp.check((select count(*) = 2 from public.cash_closes), 'one close per day');
select pg_temp.check((select counted ->> 'usd_cash' = '5' from public.cash_closes where date = '2026-12-25'), 'the last one is kept');
reset role;
select pg_temp.check((select count(*) = 3 from public.cash_closes), 'the replaced one is not lost');
select 'ALL OK v167';
