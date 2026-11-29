-- Lock down: anon gets nothing; authenticated access is governed by RLS only.
revoke all on all tables in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;

alter table public.shops enable row level security;
alter table public.members enable row level security;
alter table public.customers enable row level security;
alter table public.sales enable row level security;
alter table public.sale_payments enable row level security;
alter table public.activity_log enable row level security;

-- shops
create policy shops_select on public.shops for select to authenticated
  using (private.is_member(id));
create policy shops_update on public.shops for update to authenticated
  using (private.has_role(id, array['owner'])) with check (private.has_role(id, array['owner']));

-- members: own row or owner/manager can read; only owner manages
create policy members_select on public.members for select to authenticated
  using (user_id = (select auth.uid()) or private.has_role(shop_id, array['owner','manager']));
create policy members_insert on public.members for insert to authenticated
  with check (private.has_role(shop_id, array['owner']));
create policy members_update on public.members for update to authenticated
  using (private.has_role(shop_id, array['owner'])) with check (private.has_role(shop_id, array['owner']));
create policy members_delete on public.members for delete to authenticated
  using (private.has_role(shop_id, array['owner']));

-- customers: sales can read + insert
create policy customers_select on public.customers for select to authenticated
  using (private.has_role(shop_id, array['owner','manager','viewer','sales']));
create policy customers_insert on public.customers for insert to authenticated
  with check (private.has_role(shop_id, array['owner','manager','sales']));
create policy customers_update on public.customers for update to authenticated
  using (private.has_role(shop_id, array['owner','manager']))
  with check (private.has_role(shop_id, array['owner','manager']));
create policy customers_delete on public.customers for delete to authenticated
  using (private.has_role(shop_id, array['owner','manager']));

-- sales: sales role inserts, and reads only its own rows created today
create policy sales_select on public.sales for select to authenticated
  using (private.has_role(shop_id, array['owner','manager','viewer'])
     or (private.has_role(shop_id, array['sales']) and deleted_at is null
         and created_by = (select auth.uid()) and private.is_today(created_at)));
create policy sales_insert on public.sales for insert to authenticated
  with check (private.has_role(shop_id, array['owner','manager'])
     or (private.has_role(shop_id, array['sales']) and created_by = (select auth.uid())));
create policy sales_update on public.sales for update to authenticated
  using (private.has_role(shop_id, array['owner','manager']))
  with check (private.has_role(shop_id, array['owner','manager']));
create policy sales_delete on public.sales for delete to authenticated
  using (private.has_role(shop_id, array['owner','manager']));

-- sale_payments follow the parent sale
create policy sale_payments_select on public.sale_payments for select to authenticated
  using (private.has_role(shop_id, array['owner','manager','viewer'])
     or (private.has_role(shop_id, array['sales']) and exists (
          select 1 from public.sales s where s.id = sale_id and s.shop_id = sale_payments.shop_id
            and s.deleted_at is null and s.created_by = (select auth.uid())
            and private.is_today(s.created_at))));
create policy sale_payments_insert on public.sale_payments for insert to authenticated
  with check (private.has_role(shop_id, array['owner','manager'])
     or (private.has_role(shop_id, array['sales']) and exists (
          select 1 from public.sales s where s.id = sale_id and s.shop_id = sale_payments.shop_id
            and s.created_by = (select auth.uid()) and private.is_today(s.created_at))));
create policy sale_payments_update on public.sale_payments for update to authenticated
  using (private.has_role(shop_id, array['owner','manager']))
  with check (private.has_role(shop_id, array['owner','manager']));
create policy sale_payments_delete on public.sale_payments for delete to authenticated
  using (private.has_role(shop_id, array['owner','manager']));

-- activity_log: owner/manager read; members may only add their own login/logout rows
create policy activity_log_select on public.activity_log for select to authenticated
  using (private.has_role(shop_id, array['owner','manager']));
create policy activity_log_insert on public.activity_log for insert to authenticated
  with check (private.is_member(shop_id) and user_id = (select auth.uid())
              and action in ('login','logout'));

-- simple tables: owner/manager full, plus read/insert extras
do $$
declare t record;
begin
  for t in select * from (values
    ('purchases',       '{owner,manager,viewer}',       '{owner,manager}'),
    ('expenses',        '{owner,manager,viewer}',       '{owner,manager}'),
    ('cash_closes',     '{owner,manager,viewer}',       '{owner,manager}'),
    ('stock_opening',   '{owner,manager,viewer}',       '{owner,manager}'),
    ('debt_payments',   '{owner,manager,viewer}',       '{owner,manager}'),
    ('price_snapshots', '{owner,manager,viewer,sales}', '{owner,manager,sales}'),
    ('shop_settings',   '{owner,manager,viewer,sales}', '{owner,manager}')
  ) as v(tbl, sel, ins)
  loop
    execute format('alter table public.%I enable row level security', t.tbl);
    execute format('create policy %I on public.%I for select to authenticated using (private.has_role(shop_id, %L::text[]))', t.tbl||'_select', t.tbl, t.sel);
    execute format('create policy %I on public.%I for insert to authenticated with check (private.has_role(shop_id, %L::text[]))', t.tbl||'_insert', t.tbl, t.ins);
    execute format('create policy %I on public.%I for update to authenticated using (private.has_role(shop_id, ''{owner,manager}''::text[])) with check (private.has_role(shop_id, ''{owner,manager}''::text[]))', t.tbl||'_update', t.tbl);
    execute format('create policy %I on public.%I for delete to authenticated using (private.has_role(shop_id, ''{owner,manager}''::text[]))', t.tbl||'_delete', t.tbl);
  end loop;
end $$;

-- Seed: the shop + a pending owner (replace the e-mail with the real one later:
--   update public.members set email = 'real@example.com' where email = 'owner@dardahab.local';)
with s as (
  insert into public.shops (name_ar, customer_no) values ('دار دهب', 1) returning id
)
insert into public.members (shop_id, email, role)
select id, 'owner@dardahab.local', 'owner' from s;

insert into public.stock_opening (shop_id, karat, grams)
select id, k.karat, k.grams from public.shops,
  (values (24,0),(22,0),(21,0),(18,0),(14,0)) as k(karat, grams);
