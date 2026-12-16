-- v148 «مفاتيح الخطة» (REFERENCE §30, decision 2026-12-16). Needs v145, v146, v147.
--
-- Two plans the developer sells: basic (عادية) and full (كاملة).
-- 1. Two new switches in public.features, closed on basic, open on full,
--    and switchable per shop from the hub like the five tools:
--    * auto_prices    «تحديث الأسعار التلقائي»: closed = prices are typed by
--      hand; the server's 15-minute fetch stops writing prices for the shop.
--    * settings_tools «أدوات الإعدادات»: closed = the app locks stock,
--      expenses, the daily cash close and the activity log (data untouched).
-- 2. Staff limit per shop: basic = 1 employee, full = no limit; the
--    developer can set any number (or no limit) per shop. Enforced on the
--    server whenever an employee is added or activated.
-- 3. The plan and the staff limit become developer-only columns (an owner
--    could change shops.plan before).
--
-- Shops that exist when this runs keep everything they have today: both
-- switches 'on' and no staff limit (done once, the first time only).
-- Sales, purchases and the calculation are not touched. Safe to run twice.

-- ---------- columns + switches (first run marks existing shops) ----------
do $$
declare v_first boolean := not exists (select 1 from information_schema.columns
  where table_schema = 'public' and table_name = 'shops' and column_name = 'staff_limit_set');
begin
  alter table public.shops add column if not exists staff_limit integer;
  alter table public.shops add column if not exists staff_limit_set boolean not null default false;
  if not exists (select 1 from pg_constraint where conname = 'shops_staff_limit_check') then
    alter table public.shops add constraint shops_staff_limit_check check (staff_limit is null or staff_limit >= 0);
  end if;

  insert into public.features (key, title_ar, released, full_plan, sort) values
    ('auto_prices', 'تحديث الأسعار التلقائي', true, true, 60),
    ('settings_tools', 'أدوات الإعدادات', true, true, 70)
  on conflict (key) do nothing;

  if v_first then
    update public.shops set staff_limit = null, staff_limit_set = true;
    insert into public.shop_features (shop_id, feature, state, note, updated_by)
    select s.id, k.key, 'on', 'كان شغال قبل الخطط', 'v148'
    from public.shops s cross join (values ('auto_prices'), ('settings_tools')) k(key)
    on conflict (shop_id, feature) do nothing;
  end if;
end $$;

-- ---------- owners cannot change plan / staff limit ----------
create or replace function private.guard_license() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.license_type, new.license_until, new.license_active, new.license_note, new.license_paused, new.owner_message,
      new.lock_grace_until, new.active_theme, new.plan, new.staff_limit, new.staff_limit_set)
     is distinct from (old.license_type, old.license_until, old.license_active, old.license_note, old.license_paused, old.owner_message,
      old.lock_grace_until, old.active_theme, old.plan, old.staff_limit, old.staff_limit_set)
     and not private.is_developer() then
    raise exception 'only the developer can change the license' using errcode = '42501';
  end if;
  return new;
end $$;

-- ---------- staff limit ----------
-- Effective limit: the developer's number when set, else basic 1 / full none.
create or replace function private.staff_limit(p_shop uuid)
returns integer language sql stable security definer set search_path = '' as $$
  select case when s.staff_limit_set then s.staff_limit
              when private.plan_is_full(s.id) then null else 1 end
  from public.shops s where s.id = p_shop;
$$;

-- Active employees (not the owner, not blocked by the developer).
create or replace function private.staff_used(p_shop uuid)
returns integer language sql stable security definer set search_path = '' as $$
  select count(*)::int from public.members m
  where m.shop_id = p_shop and m.active and m.role <> 'owner' and not m.blocked_by_developer;
$$;

create or replace function private.guard_staff_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_limit integer; v_used integer;
begin
  if not new.active or new.role = 'owner' or new.blocked_by_developer then return new; end if;
  if tg_op = 'UPDATE' and old.active and old.role <> 'owner' and not old.blocked_by_developer then return new; end if;
  v_limit := private.staff_limit(new.shop_id);
  if v_limit is null then return new; end if;
  select count(*)::int into v_used from public.members m
  where m.shop_id = new.shop_id and m.id <> new.id and m.active and m.role <> 'owner' and not m.blocked_by_developer;
  if v_used >= v_limit then
    raise exception 'staff_limit_reached' using errcode = 'P0001', detail = v_limit::text;
  end if;
  return new;
end $$;

drop trigger if exists members_guard_staff_limit on public.members;
create trigger members_guard_staff_limit before insert or update on public.members
  for each row execute function private.guard_staff_limit();

-- ---------- auto prices closed: drop the server's fetched prices ----------
-- Hand-typed prices live in the shop settings, not here, so nothing manual is lost.
create or replace function private.guard_auto_prices() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.source <> 'manual' and not private.feature_open(new.shop_id, 'auto_prices') then
    return null;
  end if;
  return new;
end $$;

drop trigger if exists price_snapshots_guard_auto on public.price_snapshots;
create trigger price_snapshots_guard_auto before insert on public.price_snapshots
  for each row execute function private.guard_auto_prices();

-- ---------- app: + known keys + staff ----------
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
    'server_time', now());
end $$;

-- ---------- developer (hub) ----------
-- admin_features: + staff {limit, used, custom}. Everything else as in v145.
create or replace function private.admin_features(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return jsonb_build_object(
    'plan', (select s.plan from public.shops s where s.id = p_shop),
    'full', private.plan_is_full(p_shop),
    'staff', jsonb_build_object('limit', private.staff_limit(p_shop), 'used', private.staff_used(p_shop),
      'custom', coalesce((select s.staff_limit_set from public.shops s where s.id = p_shop), false)),
    'features', coalesce((select jsonb_agg(jsonb_build_object(
        'key', f.key, 'title_ar', f.title_ar, 'released', f.released, 'full_plan', f.full_plan,
        'state', coalesce(o.state, 'auto'), 'note', o.note, 'updated_at', o.updated_at,
        'open', private.feature_open(p_shop, f.key)) order by f.sort)
      from public.features f
      left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key), '[]'::jsonb));
end $$;

-- The effective limit (null = no limit).
create or replace function private.admin_staff_limit(p_shop uuid)
returns integer language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return private.staff_limit(p_shop);
end $$;

-- p_limit: a number, or null = no limit. Existing employees are never removed;
-- a lower limit only stops new ones.
create or replace function private.admin_set_staff_limit(p_shop uuid, p_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_limit is not null and p_limit < 0 then raise exception 'bad limit' using errcode = '22023'; end if;
  update public.shops set staff_limit = p_limit, staff_limit_set = true where id = p_shop;
  if not found then raise exception 'unknown shop' using errcode = '22023'; end if;
  return private.admin_features(p_shop);
end $$;

-- Back to the plan's default (basic 1 / full no limit).
create or replace function private.admin_reset_staff_limit(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.shops set staff_limit = null, staff_limit_set = false where id = p_shop;
  if not found then raise exception 'unknown shop' using errcode = '22023'; end if;
  return private.admin_features(p_shop);
end $$;

-- ---------- grants + public wrappers (security invoker) ----------
create or replace function public.admin_staff_limit(p_shop uuid) returns integer
language sql security invoker set search_path = '' as $$ select private.admin_staff_limit(p_shop); $$;
create or replace function public.admin_set_staff_limit(p_shop uuid, p_limit integer) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_staff_limit(p_shop, p_limit); $$;
create or replace function public.admin_reset_staff_limit(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_reset_staff_limit(p_shop); $$;

revoke execute on function private.staff_limit(uuid), private.staff_used(uuid), private.guard_staff_limit(),
  private.guard_auto_prices(), private.guard_license(), private.my_features(), private.admin_features(uuid),
  private.admin_staff_limit(uuid), private.admin_set_staff_limit(uuid, integer), private.admin_reset_staff_limit(uuid),
  public.admin_staff_limit(uuid), public.admin_set_staff_limit(uuid, integer), public.admin_reset_staff_limit(uuid)
  from public, anon;
grant execute on function private.staff_limit(uuid), private.staff_used(uuid), private.guard_staff_limit(),
  private.guard_auto_prices(), private.guard_license(), private.my_features(), private.admin_features(uuid),
  private.admin_staff_limit(uuid), private.admin_set_staff_limit(uuid, integer), private.admin_reset_staff_limit(uuid),
  public.admin_staff_limit(uuid), public.admin_set_staff_limit(uuid, integer), public.admin_reset_staff_limit(uuid)
  to authenticated;
