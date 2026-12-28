-- v193 — «السوق السوري بتطبيق السعودية» (REFERENCE §74): prices every 5
-- minutes, and the price history trims itself so the server never fills.
--
-- 1. The server's Syrian price job (`fetch-prices-15m`, made by v140) runs
--    every 5 minutes instead of 15. Only changed where it is scheduled: it is
--    not created here (it needs the project's address and the Edge Function,
--    v140). The job keeps its old name.
-- 2. private.trim_price_history(), every day at 03:17 UTC (pg_cron job
--    `price-history-trim`), for every shop on this server:
--      * price_snapshots: everything of the last 2 days; older, up to 90 days,
--        only the last gold row and the last dollar row of each day for each
--        source family (Syrian sources / world price / typed); older than 90
--        days deleted. The newest old gold and dollar rows of each family stay
--        whatever their age, so a price is always there to show.
--      * price_fetch_log: older than 7 days deleted.
--    Nothing else is read or deleted: sales, purchases, customers, debts,
--    stock, pieces and their photos, workshops, settings and the change log
--    are never touched. Same records as «تنظيف السجلات» (v177), which stays
--    as it is for the developer.
-- 3. server_version() = 193.
--
-- Not applied automatically. For the Saudi base family's servers (gold-saudi
-- and a Syrian shop built on the Saudi base), after v191 and v192.
-- NOT for Dar Dahab: its price job stays at 15 minutes. Safe to run twice.

create extension if not exists pg_cron;

-- ================================================================ 1. every 5 minutes
do $$
begin
  perform cron.alter_job(jobid, schedule := '*/5 * * * *') from cron.job where jobname = 'fetch-prices-15m';
end $$;

-- ================================================================ 2. trimming
create or replace function private.trim_price_history() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n_snap int; n_log int;
begin
  with old as (
    select id, taken_at,
           row_number() over (partition by shop_id, fam, kind order by taken_at desc) as newest,
           row_number() over (partition by shop_id, fam, kind, (taken_at at time zone 'UTC')::date order by taken_at desc) as of_day
      from (select id, shop_id, taken_at,
                   case when source in ('sp_today', 'telegram') then 'syria' else source end as fam,
                   case when gold <> '{}'::jsonb then 'gold' else 'fx' end as kind
              from public.price_snapshots
             where taken_at < now() - interval '2 days') s
  )
  delete from public.price_snapshots p
   using old
   where p.id = old.id
     and old.newest > 1
     and (old.of_day > 1 or old.taken_at < now() - interval '90 days');
  get diagnostics n_snap = row_count;

  delete from public.price_fetch_log where at < now() - interval '7 days';
  get diagnostics n_log = row_count;

  return jsonb_build_object('price_snapshots', n_snap, 'price_fetch_log', n_log);
end $$;
revoke execute on function private.trim_price_history() from public, anon, authenticated;

do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'price-history-trim';
end $$;
select cron.schedule('price-history-trim', '17 3 * * *', $$select private.trim_price_history()$$);

-- ================================================================ 3. version
create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 193 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
