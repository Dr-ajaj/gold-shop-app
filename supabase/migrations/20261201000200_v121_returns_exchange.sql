-- v1.2.1: returns (مرتجع) and exchanges (تبديل).
-- * sales.returned_at: the piece came back; the row stays (history), the app
--   leaves it out of stock/totals/debts.
-- * exchange_id links the sale of the new piece with the purchase (intake)
--   of the customer's old gold; purchases get note + customer.
-- Customer delete (with all their records) is done by the app with ordinary
-- owner/manager deletes (existing RLS): debt payments, standalone debts,
-- sales (+ sale_payments by cascade), purchases, then the customer.

alter table public.sales
  add column if not exists returned_at timestamptz,
  add column if not exists exchange_id uuid;

alter table public.purchases
  add column if not exists note text,
  add column if not exists customer_id uuid,
  add column if not exists exchange_id uuid;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'purchases_customer_fk') then
    alter table public.purchases add constraint purchases_customer_fk
      foreign key (customer_id, shop_id) references public.customers (id, shop_id);
  end if;
end $$;

create index if not exists purchases_customer_idx on public.purchases (customer_id, shop_id) where customer_id is not null;
create index if not exists sales_exchange_idx on public.sales (exchange_id) where exchange_id is not null;
create index if not exists purchases_exchange_idx on public.purchases (exchange_id) where exchange_id is not null;
