-- v177 «صحة السيرفرات»: the developer clears chosen records and takes a full
-- copy of a shop from the hub. Sales, purchases, customers, stock, pieces,
-- workshops and the change log are never deleted. Safe to run twice.

-- p_what: any of 'prices', 'logins', 'jobs'. p_keep_days 0 keeps nothing old.
create or replace function private.storage_clean(p_shop uuid, p_keep_days int, p_what text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_cut timestamptz; k int; v_out jsonb := '{}'; v_total int := 0;
begin
  if not private.is_developer() then raise exception 'developer only' using errcode = '42501'; end if;
  if p_keep_days is null or p_keep_days < 0 or p_what is null or not p_what <@ array['prices','logins','jobs'] then
    raise exception 'bad request' using errcode = '22023';
  end if;
  v_cut := now() - make_interval(days => p_keep_days);
  if 'prices' = any(p_what) then
    -- the latest gold and dollar prices stay: the app and the screen show them
    delete from public.price_snapshots where shop_id = p_shop and taken_at < v_cut
      and id is distinct from (select id from public.price_snapshots where shop_id = p_shop and gold <> '{}'::jsonb order by taken_at desc limit 1)
      and id is distinct from (select id from public.price_snapshots where shop_id = p_shop and usd_buy is not null and usd_sell is not null order by taken_at desc limit 1);
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('price_snapshots', k);
    delete from public.price_fetch_log where shop_id = p_shop and at < v_cut;
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('price_fetch_log', k);
  end if;
  if 'logins' = any(p_what) then
    delete from public.auth_events where at < v_cut;
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('auth_events', k);
    -- a session holds its device's approval: never drop one seen in the last 30 days
    delete from public.client_sessions where seen_at < least(v_cut, now() - interval '30 days');
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('client_sessions', k);
  end if;
  if 'jobs' = any(p_what) then
    delete from cron.job_run_details where end_time < v_cut;
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('cron_runs', k);
  end if;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_prune',
          jsonb_build_object('keep_days', p_keep_days, 'what', p_what, 'rows', v_total));
  return v_out || jsonb_build_object('total', v_total);
end $$;

-- The shop's data in the shape restore_shop() takes (v171). Read only.
create or replace function private.shop_export(p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare t text; v jsonb; v_rows jsonb := '{}';
begin
  if not private.is_developer() then raise exception 'developer only' using errcode = '42501'; end if;
  foreach t in array private.restore_tables() loop
    continue when to_regclass('public.' || t) is null;
    execute format('select coalesce(jsonb_agg(to_jsonb(r)), ''[]'') from public.%I r where r.shop_id = $1', t) into v using p_shop;
    v_rows := v_rows || jsonb_build_object(t, v);
  end loop;
  return jsonb_build_object(
    'format', 'gold-shop-export', 'shop', p_shop, 'at', now(), 'server', public.server_version(),
    'rows', v_rows,
    'people', (select coalesce(jsonb_object_agg(user_id, email), '{}') from public.members where shop_id = p_shop and user_id is not null));
end $$;

create or replace function public.storage_clean(p_shop uuid, p_keep_days int, p_what text[]) returns jsonb
language sql security invoker set search_path = '' as $$ select private.storage_clean(p_shop, p_keep_days, p_what); $$;
create or replace function public.shop_export(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.shop_export(p_shop); $$;

revoke execute on function private.storage_clean(uuid, int, text[]), private.shop_export(uuid),
  public.storage_clean(uuid, int, text[]), public.shop_export(uuid) from public, anon;
grant execute on function private.storage_clean(uuid, int, text[]), private.shop_export(uuid),
  public.storage_clean(uuid, int, text[]), public.shop_export(uuid) to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 177 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
