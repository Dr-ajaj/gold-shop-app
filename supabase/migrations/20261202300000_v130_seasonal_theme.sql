-- Seasonal themes (first: 'winter' = ثيم الكريسماس ❄), switched remotely by
-- the developer per shop. Each customer has their own project with one shop;
-- the developer panel of that app turns a theme on / off for it.
--
-- * shops.active_theme (text, null = none; allowed: 'winter'), set only through
--   admin_set_theme() (developer-only, like the other admin_* RPCs;
--   guard_license() refuses owners changing it directly).
-- * access_status() returns active_theme of the member's shop (the app stores
--   it and keeps it offline). A developer who is not a member gets the theme
--   of the app's shop (lowest customer_no — the shop the panel shows first).
-- * license_json() shows it to the developer only (the developer panel).
--
-- Every other field of access_status / license_json is kept exactly as in
-- 20261202200000_v129_lock_grace.sql. Nothing existing is deleted. Not
-- applied automatically.

alter table public.shops add column if not exists active_theme text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'shops_active_theme_check') then
    alter table public.shops add constraint shops_active_theme_check check (active_theme is null or active_theme in ('winter'));
  end if;
end $$;

-- Owners may update their shop row (policy); license, grace and theme are developer-only.
create or replace function private.guard_license() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.license_type, new.license_until, new.license_active, new.license_note, new.license_paused, new.owner_message, new.lock_grace_until, new.active_theme)
     is distinct from (old.license_type, old.license_until, old.license_active, old.license_note, old.license_paused, old.owner_message, old.lock_grace_until, old.active_theme)
     and not private.is_developer() then
    raise exception 'only the developer can change the license' using errcode = '42501';
  end if;
  return new;
end $$;

-- Developer panel: + active_theme (developer only).
create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active,
    'note', case when private.is_developer() then s.license_note else null end,
    'paused', s.license_paused, 'owner_message', s.owner_message,
    'lock_grace_until', case when private.is_developer() then s.lock_grace_until else null end,
    'active_theme', case when private.is_developer() then s.active_theme else null end,
    'members_used', (select count(*) from public.members m where m.shop_id = s.id and m.active and not m.blocked_by_developer))
  from public.shops s where s.id = p_shop;
$$;

-- access_status (v1.2.9) + active_theme.
create or replace function private.access_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer(); j public.join_requests; v_shop text; v_grace timestamptz; v_theme text;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is null then
    select * into j from public.join_requests x where x.user_id = (select auth.uid()) and x.approved_at is null;
    if j.user_id is not null then select s.name_ar into v_shop from public.shops s where s.id = j.shop_id; end if;
    if v_dev then select s.active_theme into v_theme from public.shops s order by s.customer_no limit 1; end if;
  else
    select s.lock_grace_until into v_grace from public.shops s where s.id = m.shop_id and s.lock_grace_until > now();
    select s.active_theme into v_theme from public.shops s where s.id = m.shop_id;
  end if;
  return jsonb_build_object(
    'developer', v_dev,
    'member', case when m.id is null then null else to_jsonb(m) end,
    'blocked', coalesce(m.blocked_by_developer, false),
    'blocked_reason', m.blocked_reason,
    'license', case when m.id is null then null else private.license_json(m.shop_id) end,
    'today', (now() at time zone 'Asia/Damascus')::date,
    'lock_grace_until', v_grace,
    'active_theme', v_theme,
    'join_request', case when j.user_id is null then null else jsonb_build_object(
      'shop_name', v_shop, 'requested_at', j.requested_at, 'rejected', j.rejected_at is not null) end,
    'rejected', m.id is null and j.user_id is null
      and exists (select 1 from public.signup_rejections r where r.user_id = (select auth.uid())));
end $$;

-- Developer: turn a theme on for the shop ('winter') or off (null / '').
create or replace function private.admin_set_theme(p_shop uuid, p_theme text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v text := nullif(btrim(coalesce(p_theme, '')), '');
begin
  perform private.require_developer();
  if v is not null and v not in ('winter') then
    raise exception 'unknown theme %', v using errcode = '22023';
  end if;
  update public.shops set active_theme = v where id = p_shop;
  if not found then raise exception 'shop not found' using errcode = 'P0002'; end if;
  return private.license_json(p_shop);
end $$;

-- ---------- grants + public wrapper (security invoker) ----------
revoke execute on function private.admin_set_theme(uuid, text) from public, anon;
grant execute on function private.admin_set_theme(uuid, text) to authenticated;

create or replace function public.admin_set_theme(p_shop uuid, p_theme text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_theme(p_shop, p_theme); $$;

revoke execute on function public.admin_set_theme(uuid, text) from public, anon;
grant execute on function public.admin_set_theme(uuid, text) to authenticated;
