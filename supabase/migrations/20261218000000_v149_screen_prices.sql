-- v149 «شاشة المحل» (decision 2026-12-16): read-only prices for the shop's
-- TV screen page, which has no login.
--
-- One function, callable without login (anon). It returns ONLY what the
-- app's «أسعار اليوم» card shows: the latest gold snapshot, the latest
-- dollar snapshot, the manual overrides and the two display settings
-- (conv_side, lira_mode). No sales, customers or anything else.
-- The screen merges them exactly like the app (manual wins per karat).
-- Nothing is written; the calculation is not touched. Safe to run twice.

create or replace function public.screen_prices()
returns jsonb language sql stable security definer set search_path = '' as $$
  with s as (select id from public.shops order by created_at limit 1)
  select jsonb_build_object(
    'gold', (select jsonb_build_object('taken_at', p.taken_at, 'gold', p.gold)
               from public.price_snapshots p, s
              where p.shop_id = s.id and p.gold <> '{}'::jsonb
              order by p.taken_at desc limit 1),
    'fx', (select jsonb_build_object('taken_at', p.taken_at, 'buy', p.usd_buy, 'sell', p.usd_sell)
             from public.price_snapshots p, s
            where p.shop_id = s.id and p.usd_buy is not null and p.usd_sell is not null
            order by p.taken_at desc limit 1),
    'settings', (select coalesce(jsonb_object_agg(t.key, t.value), '{}'::jsonb)
                   from public.shop_settings t, s
                  where t.shop_id = s.id and t.key in ('manual_gold', 'manual_fx', 'conv_side', 'lira_mode'))
  );
$$;

revoke all on function public.screen_prices() from public;
grant execute on function public.screen_prices() to anon, authenticated;
