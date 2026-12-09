-- v141 — server space (REFERENCE §21, decision 2026-12-09). Additions only.
--
-- 1. storage_status(shop): how full the database is (owner / developer).
-- 2. storage_prune(shop, keep_days): rolling cleanup of SECONDARY records only
--    (prices, price fetch log, activity log, sign-in log, device sessions, the
--    scheduler's run log), oldest first. Sales, purchases, customers, debts,
--    payments, expenses, cash closes and stock are NEVER touched, so every
--    balance stays right (his choice 2026-12-09: «السجلات الثانوية بس»).
-- 3. storage_reset(shop, confirm): full reset of the shop's records (owner /
--    developer, confirm text 'RESET'). Shop, members and settings stay.
-- 4. Daily housekeeping: the scheduler's own run log older than 30 days
--    (cron.job_run_details never empties itself; ~150 rows a day).
--
-- Size = pg_database_size(). The Supabase dashboard shows more (2026-12-09:
-- 30 MB there vs 14.8 MB here, likely WAL — not confirmed), so the alert
-- thresholds (80 % / 90 %) are taken on size × storage_overhead (default 2).

insert into public.app_config (key, value) values
  ('storage_limit_bytes', '524288000'::jsonb),   -- free plan: 500 MB
  ('storage_overhead', '2'::jsonb)               -- dashboard ≈ 2 × pg_database_size
on conflict (key) do nothing;

create or replace function private.require_owner_or_developer(p_shop uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if private.is_developer() then return; end if;
  perform private.require_owner(p_shop);
end $$;

create or replace function private.storage_status(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_db bigint := pg_database_size(current_database());
  v_limit bigint := coalesce((select (value #>> '{}')::bigint from public.app_config where key = 'storage_limit_bytes'), 524288000);
  v_over numeric := coalesce((select (value #>> '{}')::numeric from public.app_config where key = 'storage_overhead'), 2);
  v_logs bigint; v_data bigint;
begin
  perform private.require_owner_or_developer(p_shop);
  select coalesce(sum(pg_total_relation_size(c.oid)), 0) into v_logs from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where (n.nspname, c.relname) in (('public','price_snapshots'),('public','price_fetch_log'),('public','activity_log'),
          ('public','auth_events'),('public','client_sessions'),('cron','job_run_details'));
  select coalesce(sum(pg_total_relation_size(c.oid)), 0) into v_data from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r'
     and c.relname in ('sales','sale_payments','purchases','customers','customer_debts','debt_payments','expenses','cash_closes','stock_opening');
  return jsonb_build_object(
    'db_bytes', v_db,
    'used_bytes', round(v_db * v_over)::bigint,
    'limit_bytes', v_limit,
    'pct', least(100, round(100.0 * v_db * v_over / greatest(v_limit, 1), 1)),
    'logs_bytes', v_logs,
    'data_bytes', v_data,
    'oldest_log_at', (select min(taken_at) from public.price_snapshots where shop_id = p_shop),
    'warn_pct', 80, 'crit_pct', 90);
end $$;

create or replace function private.storage_prune(p_shop uuid, p_keep_days int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_cut timestamptz; n1 int; n2 int; n3 int; n4 int; n5 int; n6 int;
begin
  perform private.require_owner_or_developer(p_shop);
  if p_keep_days is null or p_keep_days < 30 then raise exception 'keep at least 30 days' using errcode = '22023'; end if;
  v_cut := now() - make_interval(days => p_keep_days);
  delete from public.price_snapshots where shop_id = p_shop and taken_at < v_cut; get diagnostics n1 = row_count;
  delete from public.price_fetch_log where shop_id = p_shop and at < v_cut; get diagnostics n2 = row_count;
  delete from public.activity_log where shop_id = p_shop and at < v_cut; get diagnostics n3 = row_count;
  delete from public.auth_events where at < v_cut; get diagnostics n4 = row_count;
  delete from public.client_sessions where seen_at < v_cut; get diagnostics n5 = row_count;
  delete from cron.job_run_details where end_time < v_cut; get diagnostics n6 = row_count;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_prune',
          jsonb_build_object('keep_days', p_keep_days, 'rows', n1 + n2 + n3 + n4 + n5 + n6));
  return jsonb_build_object('price_snapshots', n1, 'price_fetch_log', n2, 'activity_log', n3,
                            'auth_events', n4, 'client_sessions', n5, 'cron_runs', n6, 'total', n1 + n2 + n3 + n4 + n5 + n6);
end $$;

create or replace function private.storage_reset(p_shop uuid, p_confirm text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n int := 0; k int;
begin
  perform private.require_owner_or_developer(p_shop);
  if p_confirm is distinct from 'RESET' then raise exception 'confirm with RESET' using errcode = '22023'; end if;
  delete from public.debt_payments  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sale_payments  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_debts where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sales          where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.purchases      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.expenses       where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.cash_closes    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.stock_opening  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customers      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.price_snapshots where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.activity_log   where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_reset', jsonb_build_object('rows', n));
  return jsonb_build_object('total', n);
end $$;

create or replace function public.storage_status(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.storage_status(p_shop); $$;
create or replace function public.storage_prune(p_shop uuid, p_keep_days int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.storage_prune(p_shop, p_keep_days); $$;
create or replace function public.storage_reset(p_shop uuid, p_confirm text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.storage_reset(p_shop, p_confirm); $$;

revoke execute on function private.require_owner_or_developer(uuid), private.storage_status(uuid),
  private.storage_prune(uuid, int), private.storage_reset(uuid, text),
  public.storage_status(uuid), public.storage_prune(uuid, int), public.storage_reset(uuid, text) from public, anon;
grant execute on function private.require_owner_or_developer(uuid), private.storage_status(uuid),
  private.storage_prune(uuid, int), private.storage_reset(uuid, text),
  public.storage_status(uuid), public.storage_prune(uuid, int), public.storage_reset(uuid, text) to authenticated;

-- ---------- daily housekeeping: scheduler log older than 30 days ----------
select cron.schedule('trim-cron-log-daily', '17 3 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '30 days'$$);
