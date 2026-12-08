-- Server-side prices (REFERENCE.md §19, 2026-12-09). NOT APPLIED to any shop yet:
-- apply to a shop's project only with the developer's OK (step 3), AFTER deploying
-- the `fetch-prices` Edge Function there. Additions only — nothing existing changes.
--
-- 1. price_fetch_log: one row per server fetch (status + the values seen).
-- 2. admin_price_health(): for the developer panel — last good fetch per shop and
--    an alert flag when prices haven't been fetched for over an hour.
-- 3. pg_cron: fetch every 15 minutes; daily cleanup (snapshots > 90 days, log > 30 days,
--    always keeping each shop's latest gold row and latest USD row).

create table public.price_fetch_log (
  id bigint generated always as identity primary key,
  shop_id uuid not null references public.shops(id) on delete cascade,
  at timestamptz not null default now(),
  mode text not null check (mode in ('cron','user')),
  gold_status text not null,
  fx_status text not null,
  fx_source text,
  gold21 numeric,
  fx_sell numeric,
  note text
);
create index price_fetch_log_shop_idx on public.price_fetch_log (shop_id, at desc);
alter table public.price_fetch_log enable row level security;
revoke all on public.price_fetch_log from anon, authenticated;  -- server (Edge Function) only

-- ---------- developer panel: health ----------
create or replace function private.admin_price_health()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(x order by x.shop_name) from (
    select s.id as shop_id, s.name_ar as shop_name,
      h.last_run_at, h.last_gold_status, h.last_fx_status, h.last_ok_gold_at, h.last_ok_fx_at,
      (h.last_run_at is not null and (
          h.last_run_at < now() - interval '1 hour'
       or coalesce(h.last_ok_gold_at, h.first_run_at) < now() - interval '1 hour'
       or coalesce(h.last_ok_fx_at, h.first_run_at) < now() - interval '1 hour')) as alert
    from public.shops s
    left join lateral (
      select max(l.at) as last_run_at, min(l.at) as first_run_at,
        max(l.at) filter (where l.gold_status = 'ok') as last_ok_gold_at,
        max(l.at) filter (where l.fx_status = 'ok') as last_ok_fx_at,
        (array_agg(l.gold_status order by l.at desc) filter (where l.gold_status <> 'cached'))[1] as last_gold_status,
        (array_agg(l.fx_status order by l.at desc) filter (where l.fx_status <> 'cached'))[1] as last_fx_status
      from public.price_fetch_log l where l.shop_id = s.id
    ) h on true
  ) x), '[]'::jsonb);
end $$;

create or replace function public.admin_price_health() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_price_health(); $$;

revoke execute on function private.admin_price_health(), public.admin_price_health() from public, anon;
grant execute on function private.admin_price_health(), public.admin_price_health() to authenticated;

-- ---------- cleanup ----------
create or replace function private.prune_prices()
returns void language sql security definer set search_path = '' as $$
  delete from public.price_snapshots p
  where p.taken_at < now() - interval '90 days'
    and p.id <> all (array(
      (select distinct on (shop_id) id from public.price_snapshots where gold <> '{}'::jsonb order by shop_id, taken_at desc)
      union all
      (select distinct on (shop_id) id from public.price_snapshots where usd_sell is not null order by shop_id, taken_at desc)));
  delete from public.price_fetch_log where at < now() - interval '30 days';
$$;
revoke execute on function private.prune_prices() from public, anon, authenticated;

-- ---------- schedules (pg_cron + pg_net) ----------
-- The cron secret is generated here and stays in Vault; the Edge Function reads it
-- from Vault too. Replace <project-ref> and <anon key> (public) before applying.
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;
select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'prices_cron_secret', 'fetch-prices cron caller');
select cron.schedule('fetch-prices-15m', '*/15 * * * *', $$
  select net.http_post(
    url := 'https://<project-ref>.supabase.co/functions/v1/fetch-prices',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer <anon key>',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'prices_cron_secret')),
    body := '{}'::jsonb, timeout_milliseconds := 60000);
$$);
select cron.schedule('prune-prices-daily', '0 0 * * *', $$ select private.prune_prices(); $$);  -- 03:00 Damascus
