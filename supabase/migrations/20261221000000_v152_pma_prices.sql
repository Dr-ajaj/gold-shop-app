-- v152 (2026-12-17): switch `pma_prices` «أسعار الليرة من الهيئة».
--
-- Decision (د. محمد, 2026-12-17): in Syria shops the lira price of a gram of
-- 24/21/18 comes from the Syrian Precious Metals Authority's own open data
-- (pma.gov.sy) instead of USD gram × dollar rate. The dollar rate and the USD
-- grams keep their current sources. The server function fetch-prices reads the
-- authority and stores syp_buy/syp_sell inside the same gold snapshot (no new
-- column). The app and the TV screen show it as is; 22 and 14 stay USD × rate.
-- Same safety as the other prices: a jump > 15% waits for the next run to
-- confirm, and every run notes the authority's state in price_fetch_log.note
-- («pma:ok 16650», «pma:offline (...)», «pma:suspicious ...», «pma:off»).
--
-- Switch: on for every shop that exists now (first run). Turning it off for a
-- shop makes the server skip the authority, so that shop goes back to USD × rate.
-- fetch-prices treats a missing switch as on, so this file is only needed to
-- control it from the hub.
--
-- Uses v145 (features) when it is there, else does nothing. Nothing existing is changed or deleted.
-- Safe to run twice. Not applied automatically.

do $$
declare v_first boolean;
begin
  if to_regclass('public.features') is null then
    raise notice 'v152: no feature switches on this server yet (v145) — nothing to do; fetch-prices treats pma_prices as on';
    return;
  end if;
  v_first := not exists (select 1 from public.features where key = 'pma_prices');
  insert into public.features (key, title_ar, released, full_plan, sort)
  values ('pma_prices', 'أسعار الليرة من الهيئة', true, true, 65)
  on conflict (key) do nothing;
  if v_first then
    insert into public.shop_features (shop_id, feature, state, note, updated_by)
    select s.id, 'pma_prices', 'on', 'انفتح مع v152', 'v152'
    from public.shops s
    on conflict (shop_id, feature) do nothing;
  end if;
end $$;
