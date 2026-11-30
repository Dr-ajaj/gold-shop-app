-- debts_v2: standalone customer debts + method/currency/rate on debt payments.

create table public.customer_debts (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  customer_id uuid not null,
  date date not null default current_date,
  amount_usd numeric not null check (amount_usd > 0),
  note text,
  created_by uuid,
  created_at timestamptz not null default now(),
  unique (id, shop_id),
  foreign key (customer_id, shop_id) references public.customers (id, shop_id)
);
create index customer_debts_customer_idx on public.customer_debts (customer_id, shop_id);
create index customer_debts_shop_idx on public.customer_debts (shop_id);

alter table public.customer_debts enable row level security;
create policy customer_debts_select on public.customer_debts for select to authenticated
  using (private.has_role(shop_id, array['owner','manager','viewer']));
create policy customer_debts_insert on public.customer_debts for insert to authenticated
  with check (private.has_role(shop_id, array['owner','manager']));
create policy customer_debts_update on public.customer_debts for update to authenticated
  using (private.has_role(shop_id, array['owner','manager']))
  with check (private.has_role(shop_id, array['owner','manager']));
create policy customer_debts_delete on public.customer_debts for delete to authenticated
  using (private.has_role(shop_id, array['owner','manager']));

create trigger customer_debts_stamp before insert on public.customer_debts
  for each row execute function private.stamp();
create trigger customer_debts_log after insert or update or delete on public.customer_debts
  for each row execute function private.log_activity();

-- Debt payments: how it was paid (same lines as a sale) + link to a standalone debt.
alter table public.debt_payments
  add column method text not null default 'cash' check (method in ('cash','shamcash','card')),
  add column currency text not null default 'USD' check (currency in ('USD','SYP')),
  add column amount numeric,
  add column rate numeric check (rate is null or rate > 0),
  add column debt_id uuid;
update public.debt_payments set amount = amount_usd where amount is null;
alter table public.debt_payments
  alter column amount set not null,
  add constraint debt_payments_amount_pos check (amount > 0),
  add constraint debt_payments_syp_rate check (currency = 'USD' or rate is not null),
  add constraint debt_payments_debt_fk foreign key (debt_id, shop_id)
    references public.customer_debts (id, shop_id);
create index debt_payments_debt_idx on public.debt_payments (debt_id, shop_id);
