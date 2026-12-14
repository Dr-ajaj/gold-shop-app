-- v145 «مفاتيح الأدوات» (REFERENCE §26, decision 2026-12-14).
--
-- Every new tool has a switch. It ships LOCKED and HIDDEN for every shop.
-- It opens by itself for a full subscription (annual / permanent plan), and
-- the developer can open (or close) it for any shop from the hub, paid or not.
--
-- * public.features: one row per tool. `released` = the tool is built and
--   shipped; false keeps it closed everywhere whatever else is set. All the
--   rows seeded here start unreleased, so this migration opens nothing.
-- * public.shop_features: developer override per shop ('on' / 'off');
--   no row = automatic (full plan → open).
-- * shops.plan: trial / monthly / annual / permanent; null = not set
--   (counts as NOT full, so nothing opens by itself until the developer
--   sets the plan). The existing licence columns are untouched.
-- * my_features(): what the app reads (open keys + server time, used by the
--   app's clock guard and its 7/10-day offline rule).
-- * private.feature_open(shop, key): for the server guards of each new
--   tool's tables (added with the tool itself).
-- * Developer RPCs for the hub: admin_features, admin_set_feature,
--   admin_set_feature_released, admin_set_plan.
--
-- Nothing existing is changed or deleted. The calculation is not touched.
-- Not applied automatically.

-- ---------- tables ----------
create table if not exists public.features (
  key text primary key check (key ~ '^[a-z][a-z_]{1,39}$'),
  title_ar text not null,
  released boolean not null default false,
  full_plan boolean not null default true,
  sort integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.features enable row level security;
revoke all on public.features from anon, authenticated;

create table if not exists public.shop_features (
  shop_id uuid not null references public.shops(id) on delete cascade,
  feature text not null references public.features(key) on delete cascade,
  state text not null check (state in ('on', 'off')),
  note text,
  updated_at timestamptz not null default now(),
  updated_by text,
  primary key (shop_id, feature)
);
alter table public.shop_features enable row level security;
revoke all on public.shop_features from anon, authenticated;

alter table public.shops add column if not exists plan text
  check (plan is null or plan in ('trial', 'monthly', 'annual', 'permanent'));

insert into public.features (key, title_ar, sort) values
  ('scrap', 'الكسر', 10),
  ('workshop', 'الورشة', 20),
  ('custom_orders', 'طلبات التفصيل', 30),
  ('repairs', 'التصليح', 40),
  ('price_alerts', 'تنبيه حركة السعر', 50)
on conflict (key) do nothing;

-- ---------- helpers ----------
create or replace function private.plan_is_full(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select s.plan in ('annual', 'permanent') from public.shops s where s.id = p_shop), false)
    and private.license_ok(p_shop);
$$;

create or replace function private.feature_open(p_shop uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case
      when not f.released then false
      when o.state is not null then o.state = 'on'
      else f.full_plan and private.plan_is_full(p_shop)
    end
    from public.features f
    left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key
    where f.key = p_key), false);
$$;

-- The shop this caller works in: the member's shop; for a developer who is
-- not a member, the shop he views (lowest customer_no, same rule as
-- access_status' theme).
create or replace function private.caller_shop()
returns uuid language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select m.shop_id from public.members m
      where m.user_id = (select auth.uid()) and m.active and not m.blocked_by_developer
      order by m.created_at limit 1),
    case when private.is_developer()
      then (select s.id from public.shops s order by s.customer_no limit 1) end);
$$;

-- ---------- app ----------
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
    'server_time', now());
end $$;

-- ---------- developer (hub) ----------
create or replace function private.admin_features(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return jsonb_build_object(
    'plan', (select s.plan from public.shops s where s.id = p_shop),
    'full', private.plan_is_full(p_shop),
    'features', coalesce((select jsonb_agg(jsonb_build_object(
        'key', f.key, 'title_ar', f.title_ar, 'released', f.released, 'full_plan', f.full_plan,
        'state', coalesce(o.state, 'auto'), 'note', o.note, 'updated_at', o.updated_at,
        'open', private.feature_open(p_shop, f.key)) order by f.sort)
      from public.features f
      left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key), '[]'::jsonb));
end $$;

-- p_state: 'auto' (remove the override), 'on' or 'off'.
create or replace function private.admin_set_feature(p_shop uuid, p_key text, p_state text, p_note text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'unknown shop' using errcode = '22023'; end if;
  if not exists (select 1 from public.features f where f.key = p_key) then
    raise exception 'unknown feature' using errcode = '22023'; end if;
  if p_state = 'auto' then
    delete from public.shop_features where shop_id = p_shop and feature = p_key;
  elsif p_state in ('on', 'off') then
    insert into public.shop_features (shop_id, feature, state, note, updated_at, updated_by)
    values (p_shop, p_key, p_state, nullif(trim(p_note), ''), now(), (select auth.jwt() ->> 'email'))
    on conflict (shop_id, feature) do update set state = excluded.state, note = excluded.note,
      updated_at = now(), updated_by = excluded.updated_by;
  else
    raise exception 'bad state' using errcode = '22023';
  end if;
  return private.admin_features(p_shop);
end $$;

create or replace function private.admin_set_feature_released(p_key text, p_released boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_released is null then raise exception 'bad value' using errcode = '22023'; end if;
  update public.features set released = p_released, updated_at = now() where key = p_key;
  if not found then raise exception 'unknown feature' using errcode = '22023'; end if;
  return jsonb_build_object('key', p_key, 'released', p_released);
end $$;

create or replace function private.admin_set_plan(p_shop uuid, p_plan text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_plan is not null and p_plan not in ('trial', 'monthly', 'annual', 'permanent') then
    raise exception 'bad plan' using errcode = '22023'; end if;
  update public.shops set plan = p_plan where id = p_shop;
  if not found then raise exception 'unknown shop' using errcode = '22023'; end if;
  return private.admin_features(p_shop);
end $$;

-- ---------- grants + public wrappers (security invoker) ----------
revoke execute on all functions in schema private from public, anon;
grant execute on all functions in schema private to authenticated;

create or replace function public.my_features() returns jsonb
language sql security invoker set search_path = '' as $$ select private.my_features(); $$;
create or replace function public.admin_features(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_features(p_shop); $$;
create or replace function public.admin_set_feature(p_shop uuid, p_key text, p_state text, p_note text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_feature(p_shop, p_key, p_state, p_note); $$;
create or replace function public.admin_set_feature_released(p_key text, p_released boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_feature_released(p_key, p_released); $$;
create or replace function public.admin_set_plan(p_shop uuid, p_plan text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_plan(p_shop, p_plan); $$;

do $$
declare f text;
begin
  foreach f in array array[
    'my_features()', 'admin_features(uuid)', 'admin_set_feature(uuid,text,text,text)',
    'admin_set_feature_released(text,boolean)', 'admin_set_plan(uuid,text)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
