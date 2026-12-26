-- v174: the sign-in log said «دخول ناجح» for a sign-in the device protection
-- (v157) or the owner's lock had refused. It now records a refusal, with the
-- reason in `detail` (outcome stays a known key, so older apps show it too).
-- Safe to paste twice. Deletes nothing.
create or replace function private.log_auth_event(p_provider text, p_platform text, p_device text, p_app_version text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := (select auth.uid()); v_email text; m public.members; v_dev boolean := private.is_developer();
  v_outcome text; v_detail text; v_state text := 'ok';
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select email into v_email from auth.users where id = u;
  select * into m from public.members x where x.user_id = u
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is not null and m.active and not v_dev then
    v_state := case when m.locked_by_owner then 'owner_locked' else private.device_state(m.shop_id) end;
  end if;
  v_outcome := case
    when m.id is not null and m.blocked_by_developer then 'denied_blocked'
    when m.id is not null and m.active and not private.member_in_date(m.access_until) then 'denied_not_member'
    when m.id is not null and m.active and not private.license_ok(m.shop_id) and not v_dev then 'denied_license'
    when v_state <> 'ok' then 'denied_blocked'
    when m.id is not null and m.active then 'success'
    when v_dev then 'success'
    else 'denied_not_member' end;
  if m.id is not null and m.active and not m.blocked_by_developer then
    if not private.member_in_date(m.access_until) then
      v_detail := 'access_expired';
    elsif v_outcome = 'denied_blocked' then
      v_detail := case v_state when 'owner_locked' then v_state else 'device_' || v_state end;
    end if;
  end if;
  insert into public.auth_events (user_id, email, provider, platform, device, app_version, outcome, developer, shop_id, member_id, detail)
  values (u, v_email,
    case when p_provider in ('google','email') then p_provider else 'other' end,
    left(p_platform, 40), left(p_device, 120), left(p_app_version, 20), v_outcome, v_dev, m.shop_id, m.id, v_detail);
  return jsonb_build_object('outcome', v_outcome, 'detail', v_detail);
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 174 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
