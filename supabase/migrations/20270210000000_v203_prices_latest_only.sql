-- v203 — prices every minute, one stored price, profile pictures (2026-12-30).
--
-- The developer's ask (2026-12-30): «اسعار الهيئة تتحدث كل اقرب وقت ممكن و ما
-- تتسجل بيانات التحديثات القديمة بالسيرفر ... يتسجل رقم واحد و ينحذف بكل عملية
-- تسجيل جديدة و يتسجل غيرو فوقو».
--
-- * price_snapshots keeps ONE row per (shop, family, kind) per day: a new
--   price replaces the day's earlier one (trigger price_keep_latest, for every
--   writer: fetch-prices, the app, a manual price). family = sp_today and
--   telegram together («syria»), world, manual; kind = gold row or dollar row.
--   Days before today keep their last price, because two readers need a past
--   price: the price before a back-dated entry (lastGoldBefore) and «ميزان
--   الثروة»'s change since yesterday (goldBeforeToday). So the table holds at
--   most ~2 rows a day per source family, for 90 days (trim_price_history).
--   The show page's 24-hour `history` is not drawn by the app (TradingView's
--   chart is), so nothing else needs the within-day rows.
-- * price_fetch_log keeps the newest 50 lines per shop (≈ 50 minutes at one
--   run a minute; smaller than 24 hours), plus the four lines the checks need:
--   the last gold ok, the last dollar ok, the last «pma:ok» (fetch-prices'
--   36-hour hold of the authority's grams) and the shop's first line
--   (admin_price_health's alert when no price was ever fetched).
-- * pg_cron: fetch-prices every minute (job «fetch-prices-1m», replaces
--   «fetch-prices-15m», which ran every 5 minutes). Its cron.job_run_details
--   lines are kept one day (the other jobs keep 30).
-- * Profile pictures in bucket `pieces`: a member writes only
--   `<shop>/avatars/<own uid>.webp`; members of the shop read the avatars.
--
-- Per-server (not run here, run by hand on the Saudi-base server gold-saudi
-- only, 2026-12-30): fetch-prices reads its dollar sources from app_config:
--   insert into public.app_config (key, value) values ('fx_sources', '["site"]'::jsonb)
--   on conflict (key) do update set value = excluded.value, updated_at = now();
-- Without that key the function keeps the shop's price_source with the other
-- as fallback, as before.

create or replace function private.price_fam(p_source text) returns text
language sql immutable set search_path = '' as $$
  select case when p_source in ('sp_today', 'telegram') then 'syria' else coalesce(p_source, '') end
$$;

create or replace function private.price_keep_latest() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  d date := (new.taken_at at time zone 'Asia/Damascus')::date;
  f text := private.price_fam(new.source);
  g boolean := new.gold <> '{}'::jsonb;
begin
  if exists (select 1 from public.price_snapshots p
              where p.shop_id = new.shop_id and p.id <> new.id and private.price_fam(p.source) = f
                and (p.gold <> '{}'::jsonb) = g and (p.taken_at at time zone 'Asia/Damascus')::date = d
                and p.taken_at > new.taken_at) then
    -- a newer price of the same day is already there (a late sync): this one goes
    delete from public.price_snapshots where id = new.id;
  else
    delete from public.price_snapshots p
     where p.shop_id = new.shop_id and p.id <> new.id and private.price_fam(p.source) = f
       and (p.gold <> '{}'::jsonb) = g and (p.taken_at at time zone 'Asia/Damascus')::date = d
       and p.taken_at <= new.taken_at;
  end if;
  return null;
end $$;
revoke execute on function private.price_keep_latest() from public, anon, authenticated;

drop trigger if exists price_keep_latest on public.price_snapshots;
create trigger price_keep_latest after insert on public.price_snapshots
  for each row execute function private.price_keep_latest();

create or replace function private.fetch_log_keep(p_shop uuid) returns int
language plpgsql security definer set search_path = '' as $$
declare keep bigint[]; n int;
begin
  keep := array(select l.id from public.price_fetch_log l where l.shop_id = p_shop order by l.at desc limit 50)
       || array(select x from (values
            ((select l.id from public.price_fetch_log l where l.shop_id = p_shop and l.gold_status = 'ok' order by l.at desc limit 1)),
            ((select l.id from public.price_fetch_log l where l.shop_id = p_shop and l.fx_status = 'ok' order by l.at desc limit 1)),
            ((select l.id from public.price_fetch_log l where l.shop_id = p_shop and l.note like 'pma:ok%' order by l.at desc limit 1)),
            ((select l.id from public.price_fetch_log l where l.shop_id = p_shop order by l.at asc limit 1))) v(x)
          where x is not null);
  delete from public.price_fetch_log l where l.shop_id = p_shop and not (l.id = any(keep));
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function private.fetch_log_keep(uuid) from public, anon, authenticated;

create or replace function private.fetch_log_trim() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.fetch_log_keep(new.shop_id);
  return null;
end $$;
revoke execute on function private.fetch_log_trim() from public, anon, authenticated;

drop trigger if exists fetch_log_trim on public.price_fetch_log;
create trigger fetch_log_trim after insert on public.price_fetch_log
  for each row execute function private.fetch_log_trim();

-- Daily safety net (cron «price-history-trim», 03:17): the same rules for
-- anything written before the triggers, and 90 days for past days.
create or replace function private.trim_price_history() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n_snap int; n_log int := 0; n_cron int := 0; s uuid;
begin
  with r as (
    select id, taken_at,
           row_number() over (partition by shop_id, private.price_fam(source), (gold <> '{}'::jsonb) order by taken_at desc) as newest,
           row_number() over (partition by shop_id, private.price_fam(source), (gold <> '{}'::jsonb),
                              (taken_at at time zone 'Asia/Damascus')::date order by taken_at desc) as of_day
      from public.price_snapshots)
  delete from public.price_snapshots p using r
   where p.id = r.id and r.newest > 1 and (r.of_day > 1 or r.taken_at < now() - interval '90 days');
  get diagnostics n_snap = row_count;

  for s in select distinct shop_id from public.price_fetch_log loop
    n_log := n_log + private.fetch_log_keep(s);
  end loop;

  begin
    delete from cron.job_run_details d using cron.job j
     where d.jobid = j.jobid and j.jobname = 'fetch-prices-1m' and d.end_time < now() - interval '1 day';
    get diagnostics n_cron = row_count;
  exception when others then n_cron := 0;
  end;

  return jsonb_build_object('price_snapshots', n_snap, 'price_fetch_log', n_log, 'cron_runs', n_cron);
end $$;
revoke execute on function private.trim_price_history() from public, anon, authenticated;

-- The history already stored goes now.
select private.trim_price_history();

-- Every minute (was every 5). Same call, one job.
do $$
declare cmd text;
begin
  select command into cmd from cron.job where jobname in ('fetch-prices-15m', 'fetch-prices-1m') order by jobid limit 1;
  if cmd is null then
    cmd := $c$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/fetch-prices',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'prices_cron_secret')),
    body := '{}'::jsonb, timeout_milliseconds := 60000);
$c$;
  end if;
  if exists (select 1 from cron.job where jobname = 'fetch-prices-15m') then perform cron.unschedule('fetch-prices-15m'); end if;
  if exists (select 1 from cron.job where jobname = 'fetch-prices-1m') then perform cron.unschedule('fetch-prices-1m'); end if;
  perform cron.schedule('fetch-prices-1m', '* * * * *', cmd);
end $$;

-- Profile pictures: own file only, read by the shop's members.
drop policy if exists avatar_own_insert on storage.objects;
drop policy if exists avatar_own_update on storage.objects;
drop policy if exists avatar_own_delete on storage.objects;
drop policy if exists avatar_member_read on storage.objects;
create policy avatar_own_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'pieces' and private.is_member(private.piece_photo_shop(name))
    and name = split_part(name, '/', 1) || '/avatars/' || auth.uid()::text || '.webp');
create policy avatar_own_update on storage.objects for update to authenticated
  using (bucket_id = 'pieces' and private.is_member(private.piece_photo_shop(name))
    and name = split_part(name, '/', 1) || '/avatars/' || auth.uid()::text || '.webp')
  with check (bucket_id = 'pieces' and private.is_member(private.piece_photo_shop(name))
    and name = split_part(name, '/', 1) || '/avatars/' || auth.uid()::text || '.webp');
create policy avatar_own_delete on storage.objects for delete to authenticated
  using (bucket_id = 'pieces' and private.is_member(private.piece_photo_shop(name))
    and name = split_part(name, '/', 1) || '/avatars/' || auth.uid()::text || '.webp');
create policy avatar_member_read on storage.objects for select to authenticated
  using (bucket_id = 'pieces' and split_part(name, '/', 2) = 'avatars'
    and private.is_member(private.piece_photo_shop(name)));

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 203 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
