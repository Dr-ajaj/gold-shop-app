-- v1.2.9 (build 13): developer grace («مهلة») for the write lock.
--
-- The app now locks data entry on the device itself when it has not reached
-- the server for more than 3 days or when a newer build exists (and the
-- server keeps refusing writes from builds below app_config.min_build with
-- GS426). The developer can give one shop a grace period:
--
-- * shops.lock_grace_until (timestamptz, null = none), set only through
--   admin_set_lock_grace() (developer-only, like the other admin_* RPCs;
--   guard_license() refuses owners changing it directly).
-- * access_status() returns lock_grace_until of the member's shop so the app
--   can store it and relax its local lock offline too. license_json() shows
--   it to the developer only (the developer panel); nothing in the app shows
--   it to owners or staff.
-- * client_build_ok(): while now() < lock_grace_until for any shop where the
--   caller is an active member, writes from older builds are accepted.
--
-- Nothing existing is deleted or rewritten. Not applied automatically.

alter table public.shops add column if not exists lock_grace_until timestamptz;

-- Caller is an active member of a shop with a running grace.
create or replace function private.lock_grace_active() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m join public.shops s on s.id = m.shop_id
                 where m.user_id = (select auth.uid()) and m.active and not m.blocked_by_developer
                   and s.lock_grace_until is not null and s.lock_grace_until > now());
$$;

create or replace function private.client_build_ok() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.min_build() <= 0
    or (select auth.uid()) is null
    or private.session_id() is null
    or private.is_developer()
    or private.lock_grace_active()
    or exists (select 1 from public.client_sessions c
               where c.session_id = private.session_id() and c.build >= private.min_build());
$$;

-- Owners may update their shop row (policy); the grace is developer-only.
create or replace function private.guard_license() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.license_type, new.license_until, new.license_active, new.license_note, new.license_paused, new.owner_message, new.lock_grace_until)
     is distinct from (old.license_type, old.license_until, old.license_active, old.license_note, old.license_paused, old.owner_message, old.lock_grace_until)
     and not private.is_developer() then
    raise exception 'only the developer can change the license' using errcode = '42501';
  end if;
  return new;
end $$;

-- Developer panel: + lock_grace_until (developer only, like the internal note).
create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active,
    'note', case when private.is_developer() then s.license_note else null end,
    'paused', s.license_paused, 'owner_message', s.owner_message,
    'lock_grace_until', case when private.is_developer() then s.lock_grace_until else null end,
    'members_used', (select count(*) from public.members m where m.shop_id = s.id and m.active and not m.blocked_by_developer))
  from public.shops s where s.id = p_shop;
$$;

-- access_status (v1.0.0) + lock_grace_until of the member's shop.
create or replace function private.access_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer(); j public.join_requests; v_shop text; v_grace timestamptz;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is null then
    select * into j from public.join_requests x where x.user_id = (select auth.uid()) and x.approved_at is null;
    if j.user_id is not null then select s.name_ar into v_shop from public.shops s where s.id = j.shop_id; end if;
  else
    select s.lock_grace_until into v_grace from public.shops s where s.id = m.shop_id and s.lock_grace_until > now();
  end if;
  return jsonb_build_object(
    'developer', v_dev,
    'member', case when m.id is null then null else to_jsonb(m) end,
    'blocked', coalesce(m.blocked_by_developer, false),
    'blocked_reason', m.blocked_reason,
    'license', case when m.id is null then null else private.license_json(m.shop_id) end,
    'today', (now() at time zone 'Asia/Damascus')::date,
    'lock_grace_until', v_grace,
    'join_request', case when j.user_id is null then null else jsonb_build_object(
      'shop_name', v_shop, 'requested_at', j.requested_at, 'rejected', j.rejected_at is not null) end,
    'rejected', m.id is null and j.user_id is null
      and exists (select 1 from public.signup_rejections r where r.user_id = (select auth.uid())));
end $$;

-- Developer: grant a grace until p_until (null or a past time cancels it).
create or replace function private.admin_set_lock_grace(p_shop uuid, p_until timestamptz)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.shops set lock_grace_until = case when p_until > now() then p_until else null end where id = p_shop;
  if not found then raise exception 'shop not found' using errcode = 'P0002'; end if;
  return private.license_json(p_shop);
end $$;

-- ---------- grants + public wrapper (security invoker) ----------
revoke execute on function private.lock_grace_active(), private.admin_set_lock_grace(uuid, timestamptz) from public, anon;
grant execute on function private.lock_grace_active(), private.admin_set_lock_grace(uuid, timestamptz) to authenticated;

create or replace function public.admin_set_lock_grace(p_shop uuid, p_until timestamptz default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_lock_grace(p_shop, p_until); $$;

revoke execute on function public.admin_set_lock_grace(uuid, timestamptz) from public, anon;
grant execute on function public.admin_set_lock_grace(uuid, timestamptz) to authenticated;
