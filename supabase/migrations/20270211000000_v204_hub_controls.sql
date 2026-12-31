-- v204: what the hub controls in one shop.
--   1. The message to the owner may end by itself. It is hidden where it is
--      read, so the published apps obey it without an update.
--   2. The karats of the shop: by its package, or a list set by hand.
--   3. The logs of the server cleaned every day, on or off (off at first).
--   4. The overview says when the shop was made.
--   5. Dead push tokens that the hub's answers name are removed every hour.
-- Needs v203. Deletes nothing when it runs. Safe to run twice. Not applied
-- automatically.

create table if not exists private.hub_controls (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  message_until timestamptz,          -- null = no end
  karats integer[],                   -- null = by the package
  clean_on boolean not null default false,
  clean_days integer not null default 30,
  clean_what text[] not null default array['prices','logins','jobs'],
  clean_last timestamptz,
  clean_rows integer
);
alter table private.hub_controls enable row level security;
revoke all on private.hub_controls from public, anon, authenticated;

-- ---------------------------------------------------------------- 1 + 4. message, created_at

-- As in v194, plus owner_message_until and created_at.
create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active,
    'note', case when private.is_developer() then s.license_note else null end,
    'paused', s.license_paused,
    'owner_message', case when h.message_until <= now() then null else s.owner_message end,
    'owner_message_until', case when h.message_until > now() and s.owner_message is not null then h.message_until end,
    'lock_grace_until', case when private.is_developer() then s.lock_grace_until else null end,
    'active_theme', case when private.is_developer() then s.active_theme else null end,
    'plan', s.plan,
    'created_at', case when private.is_developer() then s.created_at else null end,
    'members_used', (select count(*) from public.members m where m.shop_id = s.id and m.active and not m.blocked_by_developer))
  from public.shops s left join private.hub_controls h on h.shop_id = s.id where s.id = p_shop;
$$;

-- The old form goes away: two forms would leave a call with two arguments open.
drop function if exists public.admin_set_owner_message(uuid, text);
drop function if exists private.admin_set_owner_message(uuid, text);
create or replace function private.admin_set_owner_message(p_shop uuid, p_message text, p_minutes integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v text := nullif(left(trim(p_message), 1000), '');
begin
  perform private.require_developer();
  if p_minutes is not null and p_minutes not between 1 and 5256000 then -- ten years
    raise exception 'bad duration' using errcode = '22023';
  end if;
  update public.shops set owner_message = v where id = p_shop;
  if not found then raise exception 'shop not found' using errcode = 'P0002'; end if;
  insert into private.hub_controls as h (shop_id, message_until)
  values (p_shop, case when v is not null then now() + make_interval(mins => p_minutes) end)
  on conflict (shop_id) do update set message_until = excluded.message_until;
  return private.license_json(p_shop);
end $$;

-- ---------------------------------------------------------------- 2. karats

-- By the package: the first [count] of 21, 18, 24, 22, 14; no count = all.
create or replace function private.karats_enabled(p_shop uuid)
returns integer[] language sql stable security definer set search_path = '' as $$
  select coalesce((select h.karats from private.hub_controls h where h.shop_id = p_shop),
    (array[21,18,24,22,14])[1:coalesce(private.feature_limit(p_shop, 'shop_limits', 'karats'), 5)]);
$$;

create or replace function private.admin_karats(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v integer[];
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'shop not found' using errcode = 'P0002'; end if;
  select h.karats into v from private.hub_controls h where h.shop_id = p_shop;
  return jsonb_build_object('mode', case when v is null then 'auto' else 'manual' end,
    'enabled', to_jsonb(private.karats_enabled(p_shop)),
    'plan_count', private.feature_limit(p_shop, 'shop_limits', 'karats'),
    'all', (select jsonb_agg(k order by k desc) from (select unnest(array[24,22,21,18,14] || coalesce(v, '{}')) k group by 1) x));
end $$;

create or replace function private.admin_set_karats(p_shop uuid, p_karats integer[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v integer[];
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'shop not found' using errcode = 'P0002'; end if;
  if p_karats is not null then
    select array_agg(k order by k desc) into v from (select distinct unnest(p_karats) k) x;
    if v is null or exists (select 1 from unnest(v) k where k is null or k not between 1 and 24) then
      raise exception 'bad karats' using errcode = '22023'; end if;
  end if;
  insert into private.hub_controls (shop_id, karats) values (p_shop, v)
  on conflict (shop_id) do update set karats = excluded.karats;
  return private.admin_karats(p_shop);
end $$;

-- As in v172, but the karats are named now, not counted: a new sale or a new
-- piece on display needs an enabled one. What is saved stays and can still be
-- edited; buying (old gold, scrap) has no check.
create or replace function private.guard_karat_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_on integer[] := private.karats_enabled(new.shop_id); v_old integer;
begin
  if new.deleted_at is not null or new.karat = any (v_on) then return new; end if;
  if tg_op = 'UPDATE' then
    if old.karat = new.karat then return new; end if;
  else
    execute format('select karat from public.%I where id = $1', tg_table_name) into v_old using new.id;
    if v_old is not null then return new; end if; -- an upsert: checked as an update
  end if;
  raise exception 'feature_limit_reached' using errcode = 'P0001', detail = cardinality(v_on)::text, hint = 'karats';
end $$;

-- As in v172, plus karats_enabled. `karats` (those in use) stays for the
-- published apps.
create or replace function private.my_features()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  v_shop := private.caller_shop();
  return jsonb_build_object(
    'shop_id', v_shop,
    'open', coalesce((select jsonb_agg(f.key order by f.sort) from public.features f
                      where v_shop is not null and private.feature_open(v_shop, f.key)), '[]'::jsonb),
    'known', coalesce((select jsonb_agg(f.key order by f.sort) from public.features f), '[]'::jsonb),
    'staff', case when v_shop is null then null else jsonb_build_object(
      'limit', private.staff_limit(v_shop), 'used', private.staff_used(v_shop)) end,
    'limits', coalesce((select jsonb_object_agg(l.feature, l.limits) from public.shop_feature_limits l
                        where l.shop_id = v_shop), '{}'::jsonb),
    'karats', case when private.feature_limit(v_shop, 'shop_limits', 'karats') is null then null
                   else to_jsonb(private.karats_used(v_shop, '00000000-0000-0000-0000-000000000000')) end,
    'karats_enabled', case when v_shop is null then null else to_jsonb(private.karats_enabled(v_shop)) end,
    'server_time', now());
end $$;

-- ---------------------------------------------------------------- 3. daily cleaning

-- The deletions of v177, for the button and for the daily job.
create or replace function private.storage_clean_run(p_shop uuid, p_keep_days int, p_what text[], p_by text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_cut timestamptz; k int; v_out jsonb := '{}'; v_total int := 0;
begin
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
  if v_total > 0 or p_by <> 'daily' then -- a daily run that found nothing leaves no line
    insert into public.activity_log (shop_id, user_id, email, action, entity, details)
    values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_prune',
            jsonb_build_object('keep_days', p_keep_days, 'what', p_what, 'rows', v_total, 'by', p_by));
  end if;
  return v_out || jsonb_build_object('total', v_total);
end $$;

create or replace function private.storage_clean(p_shop uuid, p_keep_days int, p_what text[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_developer() then raise exception 'developer only' using errcode = '42501'; end if;
  return private.storage_clean_run(p_shop, p_keep_days, p_what, 'hub');
end $$;

create or replace function private.storage_clean_daily() returns void
language plpgsql security definer set search_path = '' as $$
declare h private.hub_controls;
begin
  for h in select * from private.hub_controls where clean_on loop
    update private.hub_controls set clean_last = now(),
      clean_rows = (private.storage_clean_run(h.shop_id, h.clean_days, h.clean_what, 'daily') ->> 'total')::int
    where shop_id = h.shop_id;
  end loop;
end $$;

create or replace function private.admin_auto_clean(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare h private.hub_controls;
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'shop not found' using errcode = 'P0002'; end if;
  select * into h from private.hub_controls x where x.shop_id = p_shop;
  return jsonb_build_object('on', coalesce(h.clean_on, false), 'keep_days', coalesce(h.clean_days, 30),
    'what', to_jsonb(coalesce(h.clean_what, array['prices','logins','jobs'])),
    'last_run', h.clean_last, 'last_rows', h.clean_rows);
end $$;

create or replace function private.admin_set_auto_clean(p_shop uuid, p_on boolean, p_keep_days integer, p_what text[])
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'shop not found' using errcode = 'P0002'; end if;
  if p_on is null or p_keep_days is null or p_keep_days not between 1 and 3650
     or coalesce(cardinality(p_what), 0) = 0 or not p_what <@ array['prices','logins','jobs'] then
    raise exception 'bad request' using errcode = '22023';
  end if;
  insert into private.hub_controls (shop_id, clean_on, clean_days, clean_what) values (p_shop, p_on, p_keep_days, p_what)
  on conflict (shop_id) do update set clean_on = excluded.clean_on, clean_days = excluded.clean_days, clean_what = excluded.clean_what;
  return private.admin_auto_clean(p_shop);
end $$;

-- ---------------------------------------------------------------- 5. dead push tokens

-- The hub's push function answers {"sent":n,"failed":n,"dead":[tokens]};
-- pg_net keeps its answers for six hours. Only the tokens listed there go.
create or replace function private.push_dead_tokens() returns integer
language plpgsql security definer set search_path = '' as $$
declare c text; n integer := 0; k integer;
begin
  if to_regclass('net._http_response') is null then return 0; end if;
  for c in execute $q$select content from net._http_response where status_code = 200 and content like '{%"dead"%'$q$ loop
    begin
      delete from public.push_tokens t where jsonb_typeof(c::jsonb -> 'dead') = 'array' and c::jsonb -> 'dead' ? t.token;
      get diagnostics k = row_count; n := n + k;
    exception when data_exception then null; -- cut short or not JSON
    end;
  end loop;
  return n;
end $$;

do $$
begin
  if exists (select 1 from pg_catalog.pg_proc p join pg_catalog.pg_namespace s on s.oid = p.pronamespace where s.nspname = 'cron' and p.proname = 'schedule') then
    perform cron.schedule('hub-clean-daily', '41 1 * * *', 'select private.storage_clean_daily()');
    perform cron.schedule('push-dead-tokens-hourly', '37 * * * *', 'select private.push_dead_tokens()');
  end if;
end $$;

-- ---------------------------------------------------------------- doors

create or replace function public.admin_set_owner_message(p_shop uuid, p_message text, p_minutes integer default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_owner_message(p_shop, p_message, p_minutes); $$;
create or replace function public.admin_karats(p_shop uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_karats(p_shop); $$;
create or replace function public.admin_set_karats(p_shop uuid, p_karats integer[] default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_karats(p_shop, p_karats); $$;
create or replace function public.admin_auto_clean(p_shop uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_auto_clean(p_shop); $$;
create or replace function public.admin_set_auto_clean(p_shop uuid, p_on boolean, p_keep_days integer default 30, p_what text[] default array['prices','logins','jobs']) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_auto_clean(p_shop, p_on, p_keep_days, p_what); $$;

do $$
declare f text;
begin
  foreach f in array array['admin_set_owner_message(uuid, text, integer)', 'admin_karats(uuid)', 'admin_set_karats(uuid, integer[])',
    'admin_auto_clean(uuid)', 'admin_set_auto_clean(uuid, boolean, integer, text[])'] loop
    execute format('revoke execute on function private.%s, public.%s from public, anon', f, f);
    execute format('grant execute on function private.%s, public.%s to authenticated', f, f);
  end loop;
  foreach f in array array['karats_enabled(uuid)', 'storage_clean_run(uuid, int, text[], text)', 'storage_clean_daily()', 'push_dead_tokens()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
end $$;

-- The hub's staff. Clearing now stays the developer's own (v186), so the
-- daily one is his too to switch; the staff of the servers may see it.
insert into private.staff_acts (fn, keys, writes) values
  ('admin_karats',     '{tools.switches,tools.package}', false),
  ('admin_set_karats', '{tools.package}', true),
  ('admin_auto_clean', '{care.servers}', false)
on conflict (fn) do update set keys = excluded.keys, writes = excluded.writes;

-- staff_call (v186) reads its arguments from JSON and knew only text lists:
-- the same line, for a list of numbers.
do $$
declare v text := pg_get_functiondef('private.staff_call(text, text, text, jsonb)'::regprocedure);
begin
  if position('integer[]' in v) = 0 then
    v := replace(v, 'when f.types[i - 1] = ''text[]''::regtype then',
      'when f.types[i - 1] = ''integer[]''::regtype then format(''case when jsonb_typeof($1 -> %L) = ''''array'''' then array(select jsonb_array_elements_text($1 -> %L)::integer) end'', n, n)
             when f.types[i - 1] = ''text[]''::regtype then');
    if position('integer[]' in v) = 0 then raise exception 'staff_call is not the one of v186'; end if;
    execute v;
  end if;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 204 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
