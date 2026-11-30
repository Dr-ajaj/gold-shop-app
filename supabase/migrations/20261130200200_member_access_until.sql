-- v1.1: optional per-member access expiry, controlled by the shop owner.
-- members.access_until: last day (Damascus, inclusive) the member may use the shop;
-- null = open (default). Expired members count as inactive in RLS. Owner rows cannot expire.
-- Sign-ins of expired members are logged as denied_not_member with detail 'access_expired'.

alter table public.members add column access_until date;

create or replace function private.member_in_date(p_until date)
returns boolean language sql stable set search_path = '' as $$
  select p_until is null or p_until >= (now() at time zone 'Asia/Damascus')::date;
$$;
grant execute on function private.member_in_date(date) to authenticated;

create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and private.member_in_date(m.access_until))
    and private.license_ok(p_shop);
$$;

create or replace function private.has_role(p_shop uuid, p_roles text[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and private.member_in_date(m.access_until)
      and m.role = any (p_roles))
    and private.license_ok(p_shop);
$$;

create or replace function private.guard_member_limits() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_developer() then return new; end if;
  if new.role = 'owner' and (tg_op = 'INSERT' or old.role <> 'owner') then
    raise exception 'only the developer can grant the owner role' using errcode = '42501';
  end if;
  if new.role = 'owner' and new.access_until is not null
     and (tg_op = 'INSERT' or new.access_until is distinct from old.access_until) then
    raise exception 'owner access cannot expire' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function private.log_auth_event(p_provider text, p_platform text, p_device text, p_app_version text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := (select auth.uid()); v_email text; m public.members; v_dev boolean := private.is_developer();
  v_outcome text; v_detail text;
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select email into v_email from auth.users where id = u;
  select * into m from public.members x where x.user_id = u
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  v_outcome := case
    when m.id is not null and m.blocked_by_developer then 'denied_blocked'
    when m.id is not null and m.active and not private.member_in_date(m.access_until) then 'denied_not_member'
    when m.id is not null and m.active and not private.license_ok(m.shop_id) and not v_dev then 'denied_license'
    when m.id is not null and m.active then 'success'
    when v_dev then 'success'
    else 'denied_not_member' end;
  if m.id is not null and m.active and not m.blocked_by_developer and not private.member_in_date(m.access_until) then
    v_detail := 'access_expired';
  end if;
  insert into public.auth_events (user_id, email, provider, platform, device, app_version, outcome, developer, shop_id, member_id, detail)
  values (u, v_email,
    case when p_provider in ('google','email') then p_provider else 'other' end,
    left(p_platform, 40), left(p_device, 120), left(p_app_version, 20), v_outcome, v_dev, m.shop_id, m.id, v_detail);
  return jsonb_build_object('outcome', v_outcome, 'detail', v_detail);
end $$;
