-- v156 (2026-12-24, approved by the developer): a blocked device could still
-- read and write. v142 added device_blocked() to is_member() only, while the
-- RLS policies (and require_owner) check has_role(). Same check here.
-- The check is written inline (same rule as device_blocked) because has_role
-- runs once per row: a nested function call made big reads much slower.
-- Server only, no app change; safe to paste twice.
create or replace function private.has_role(p_shop uuid, p_roles text[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and private.member_in_date(m.access_until)
      and m.role = any (p_roles))
    and private.license_ok(p_shop)
    and (not exists (select 1 from public.client_sessions c
           join public.client_devices d on d.device_id = c.device_id
           where c.session_id = private.session_id() and d.blocked)
         or private.is_developer());
$$;
