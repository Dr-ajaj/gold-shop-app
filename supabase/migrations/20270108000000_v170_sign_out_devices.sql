-- v170: «تسجيل الخروج من كل الأجهزة» for the shop owner, and a live
-- «آخر ظهور» per device. Deleting the auth session stops the refresh token;
-- the app asks device_ping() and signs itself out without waiting for that.

-- False = this session was signed out. Also keeps the device's last_seen fresh.
create or replace function private.device_ping() returns boolean
language plpgsql security definer set search_path = '' as $$
declare s uuid := private.session_id(); u uuid := (select auth.uid());
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if s is null then return true; end if;
  if not exists (select 1 from auth.sessions x where x.id = s and x.user_id = u) then return false; end if;
  update public.client_devices d set last_seen = now() from public.client_sessions c
  where c.session_id = s and c.user_id = u and d.device_id = c.device_id and d.user_id = u;
  return true;
end $$;

-- Every member of the shop, on every device, except the session asking.
-- The developer's sessions are never the owner's to end.
create or replace function private.owner_sign_out_all(p_shop uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_shop_owner(p_shop);
  if private.session_id() is null then raise exception 'no session' using errcode = '42501'; end if;
  delete from auth.sessions s
  using public.members m
  where m.shop_id = p_shop and m.user_id = s.user_id
    and not private.is_developer_email(m.email)
    and s.id <> private.session_id();
  return private.devices_json(p_shop);
end $$;

revoke execute on function private.device_ping(), private.owner_sign_out_all(uuid) from public, anon;
grant execute on function private.device_ping(), private.owner_sign_out_all(uuid) to authenticated;

create or replace function public.device_ping() returns boolean
language sql security invoker set search_path = '' as $$ select private.device_ping(); $$;
create or replace function public.owner_sign_out_all(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.owner_sign_out_all(p_shop); $$;
revoke execute on function public.device_ping(), public.owner_sign_out_all(uuid) from public, anon;
grant execute on function public.device_ping(), public.owner_sign_out_all(uuid) to authenticated;
create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 170 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
