-- v197 — «الورشة» in the books of the Saudi base (owner's method, 2026-12-28).
--
-- What the app now does on the Saudi base (Dar Dahab is not touched):
--   * gold handed to a workshop leaves the stock, finished work received
--     comes back in; cash wages leave the cash drawer;
--   * a custom order's upfront money goes into the drawer when it is paid,
--     held for the customer; delivering records the sale (delivered weight
--     and karat at the agreed price), the rest paid then or left as the
--     customer's debt;
--   * a repair's fee goes into the drawer (upfront, then the rest at
--     delivery, or the rest as a debt); shop gold added to it leaves the stock
--     and is charged on top of the fee.
--
-- 1. public.shop_orders keeps what the delivery did and the repair gold:
--      sale_id          the sale recorded when a custom order was delivered
--      delivered_on     the day it was delivered
--      paid_on_delivery money taken at delivery (USD; a repair's rest)
--      debt_id          the customer's debt a repair delivered on account left
--      added_karat, added_weight, added_charge
--                       shop gold put into a repair and what it costs (USD)
--    Plain columns of a table that already has its RLS (owner / manager, the
--    tool's switch, v147), its branch (v190), its stamps and its sync: the new
--    columns follow them. Nothing else changes and no row is rewritten.
-- 2. server_version() = 197.
--
-- An app without this SQL keeps working: an order row whose new columns are
-- empty is sent without them, and one that carries them (a delivery, shop
-- gold) waits in the app's «rejected» list until this is pasted.
--
-- Not applied by Claude. Paste in the SQL Editor of the server the Saudi base
-- shops use (gold-saudi), after v196. Safe to run twice.

-- ================================================================ 1. columns
alter table public.shop_orders add column if not exists sale_id uuid;
alter table public.shop_orders add column if not exists delivered_on date;
alter table public.shop_orders add column if not exists paid_on_delivery numeric not null default 0;
alter table public.shop_orders add column if not exists debt_id uuid;
alter table public.shop_orders add column if not exists added_karat integer;
alter table public.shop_orders add column if not exists added_weight numeric not null default 0;
alter table public.shop_orders add column if not exists added_charge numeric not null default 0;

alter table public.shop_orders drop constraint if exists shop_orders_v197_check;
alter table public.shop_orders add constraint shop_orders_v197_check check (
  paid_on_delivery >= 0
  and added_weight >= 0
  and added_charge >= 0
  and (added_karat is null or added_karat between 1 and 24)
  and (added_weight = 0 or added_karat is not null)
  -- Shop gold goes into a repair, never into a custom order (that one is sold).
  and (kind = 'repair' or (added_weight = 0 and added_charge = 0))
);

-- A sale is linked to one order at most.
create unique index if not exists shop_orders_sale_idx on public.shop_orders (shop_id, sale_id) where sale_id is not null;

-- ================================================================ 2. version
create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 197 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
