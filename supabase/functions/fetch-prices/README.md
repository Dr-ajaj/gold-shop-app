# fetch-prices (Edge Function)

Server-side gold + USD/SYP prices for ONE shop's Supabase project
(decision 2026-12-09, REFERENCE.md §19). **Not deployed to Dar Dahab yet**; a lab
copy runs on the developer's gold-hub project (schema `price_lab`).

- `parsers.ts`: TypeScript port of `packages/gold_core/lib/src/sources/*`.
  Test: `node --experimental-strip-types supabase/functions/fetch-prices/parsers_test.mjs`
  (same 6 cases + fixtures as `gold_core/test/sources_test.dart`).
- `index.ts`: cron (every minute since v203, job `fetch-prices-1m`, Vault secret) → all shops; signed-in member →
  own shop, throttled to one real fetch per 90 s. Writes `price_snapshots` exactly
  like the app (gold row `sp_today`; fx row `sp_today|telegram`, by the shop's
  `price_source` setting with the other as fallback). Rejects a jump > 15 % unless
  the previous run saw the same value. Every run → `price_fetch_log`.
- `PRICES_SCHEMA` env (default `public`); the lab deploy uses `price_lab`.
- `lab_gold_hub.sql`, `lab_gold_hub_cron.sql`: what was applied on gold-hub.
- v203 (2026-12-30, gold-saudi): `price_snapshots` keeps one row per kind a day
  (trigger `price_keep_latest`; past days keep their last price for back-dated
  entries and «ميزان الثروة»), `price_fetch_log` keeps 50 lines per shop plus the
  last ok lines; dollar sources per server from `app_config.fx_sources`
  (gold-saudi: `["site"]`); an authority-only gold row when الليرة اليوم's gold fails.
