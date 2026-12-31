-- Dar Dahab's server only (it runs the main-branch schema, not the latest code).
-- Three small things of v204, under the same names, so that v204 can still
-- come later:
--   1. the message to the owner may end by itself;
--   2. the logs of the server cleaned every day, on or off (off at first);
--   3. the overview says when the shop was made.
-- It only adds. The one function it changes, private.license_json, keeps the
-- text this server has, with one line replaced. If anything is not as
-- expected it stops with a message and changes nothing. It does not touch
-- server_version. Safe to run twice. Not applied automatically.
begin;

do $$
begin
  if to_regclass('public.shops') is null or to_regclass('public.activity_log') is null
     or to_regprocedure('private.license_json(uuid)') is null or to_regprocedure('private.require_developer()') is null
     or to_regprocedure('private.is_developer()') is null
     or coalesce(to_regprocedure('public.admin_set_owner_message(uuid, text)'), to_regprocedure('public.admin_set_owner_message(uuid, text, integer)')) is null then
    raise exception 'This server is not as expected. Nothing was changed.';
  end if;
end $$;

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

-- ---------------------------------------------------------------- 1 + 3. message, created_at

do $$
declare
  v text := pg_get_functiondef('private.license_json(uuid)'::regprocedure);
  c_old constant text := '''owner_message'', s.owner_message,';
begin
  if position('owner_message_until' in v) > 0 then return; end if;
  if (length(v) - length(replace(v, c_old, ''))) <> length(c_old) then
    raise exception 'license_json is not as expected. Nothing was changed.';
  end if;
  execute replace(v, c_old, $n$'owner_message', case when (select h.message_until from private.hub_controls h where h.shop_id = s.id) <= now() then null else s.owner_message end,
    'owner_message_until', case when s.owner_message is not null then (select h.message_until from private.hub_controls h where h.shop_id = s.id and h.message_until > now()) end,
    'created_at', case when private.is_developer() then s.created_at else null end,$n$);
end $$;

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

-- ---------------------------------------------------------------- 2. daily cleaning

-- The logs only: prices, sign-ins, job runs. Never sales, purchases, customers,
-- stock, workshops or the change log. A table this server lacks is passed over.
create or replace function private.storage_clean_run(p_shop uuid, p_keep_days int, p_what text[], p_by text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_cut timestamptz; k int; v_out jsonb := '{}'; v_total int := 0;
begin
  if p_keep_days is null or p_keep_days < 0 or p_what is null or not p_what <@ array['prices','logins','jobs'] then
    raise exception 'bad request' using errcode = '22023';
  end if;
  v_cut := now() - make_interval(days => p_keep_days);
  if 'prices' = any(p_what) and to_regclass('public.price_snapshots') is not null then
    -- the latest gold and dollar prices stay: the app shows them
    delete from public.price_snapshots where shop_id = p_shop and taken_at < v_cut
      and id is distinct from (select id from public.price_snapshots where shop_id = p_shop and gold <> '{}'::jsonb order by taken_at desc limit 1)
      and id is distinct from (select id from public.price_snapshots where shop_id = p_shop and usd_buy is not null and usd_sell is not null order by taken_at desc limit 1);
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('price_snapshots', k);
  end if;
  if 'prices' = any(p_what) and to_regclass('public.price_fetch_log') is not null then
    delete from public.price_fetch_log where shop_id = p_shop and at < v_cut;
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('price_fetch_log', k);
  end if;
  if 'logins' = any(p_what) and to_regclass('public.auth_events') is not null then
    delete from public.auth_events where at < v_cut;
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('auth_events', k);
  end if;
  if 'logins' = any(p_what) and to_regclass('public.client_sessions') is not null then
    -- a session holds its device's approval: never drop one seen in the last 30 days
    delete from public.client_sessions where seen_at < least(v_cut, now() - interval '30 days');
    get diagnostics k = row_count; v_total := v_total + k; v_out := v_out || jsonb_build_object('client_sessions', k);
  end if;
  if 'jobs' = any(p_what) and to_regclass('cron.job_run_details') is not null then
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

do $$
begin
  if exists (select 1 from pg_catalog.pg_proc p join pg_catalog.pg_namespace s on s.oid = p.pronamespace where s.nspname = 'cron' and p.proname = 'schedule') then
    perform cron.schedule('hub-clean-daily', '41 1 * * *', 'select private.storage_clean_daily()');
  end if;
end $$;

-- ---------------------------------------------------------------- doors

create or replace function public.admin_set_owner_message(p_shop uuid, p_message text, p_minutes integer default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_owner_message(p_shop, p_message, p_minutes); $$;
create or replace function public.admin_auto_clean(p_shop uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_auto_clean(p_shop); $$;
create or replace function public.admin_set_auto_clean(p_shop uuid, p_on boolean, p_keep_days integer default 30, p_what text[] default array['prices','logins','jobs']) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_auto_clean(p_shop, p_on, p_keep_days, p_what); $$;

do $$
declare f text;
begin
  foreach f in array array['admin_set_owner_message(uuid, text, integer)', 'admin_auto_clean(uuid)', 'admin_set_auto_clean(uuid, boolean, integer, text[])'] loop
    execute format('revoke execute on function private.%s, public.%s from public, anon', f, f);
    execute format('grant execute on function private.%s, public.%s to authenticated', f, f);
  end loop;
  foreach f in array array['storage_clean_run(uuid, int, text[], text)', 'storage_clean_daily()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;
