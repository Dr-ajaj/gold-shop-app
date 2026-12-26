-- v175 (2026-12-26, the developer's ask): blocking a person's browser now shuts
-- every browser of that account, a private window and a cleared one included,
-- whether the shop's device protection is on or off. A browser has no hardware
-- id, so before this a new window only counted as «a new device».
-- * device_approvals.barred marks a block of a device that had been let in.
-- * Approving one browser of the account again lifts it; a developer's block
--   is lifted only by the developer.
-- * Phones and Windows are untouched by a browser's block; a blocked phone is
--   now refused with the protection off too.
-- Safe to paste twice. Deletes no records.
alter table public.device_approvals add column if not exists barred boolean not null default false;
create index if not exists device_approvals_barred_idx on public.device_approvals (user_id, shop_id) where barred;

-- This session's device is blocked for the shop, itself or as a browser. A
-- session that names no device counts as a browser.
create or replace function private.device_barred(p_shop uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.device_approvals a
    join public.client_devices d on d.device_id = a.device_id
    left join public.client_sessions c on c.session_id = private.session_id() and c.user_id = a.user_id
    left join public.client_devices here on here.device_id = c.device_id
    where a.user_id = (select auth.uid()) and a.shop_id = p_shop and a.barred
      and (a.device_id = c.device_id
        or (coalesce(d.platform, 'web') = 'web' and coalesce(here.platform, 'web') = 'web')));
$$;
revoke execute on function private.device_barred(uuid) from public, anon, authenticated;

create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and not m.locked_by_owner and private.member_in_date(m.access_until))
    and private.license_ok(p_shop)
    and ((not private.device_barred(p_shop)
          and not exists (select 1 from public.client_sessions c
            join public.client_devices d on d.device_id = c.device_id
            where c.session_id = private.session_id() and d.blocked)
          and (not exists (select 1 from public.shop_device_rules r where r.shop_id = p_shop and r.enabled)
            or exists (select 1 from public.client_sessions c
                 join public.device_approvals a on a.device_id = c.device_id and a.user_id = c.user_id
                 where c.session_id = private.session_id() and c.user_id = (select auth.uid())
                   and a.shop_id = p_shop and a.status = 'approved')))
         or private.is_developer());
$$;

create or replace function private.has_role(p_shop uuid, p_roles text[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and not m.locked_by_owner and private.member_in_date(m.access_until)
      and m.role = any (p_roles))
    and private.license_ok(p_shop)
    and ((not private.device_barred(p_shop)
          and not exists (select 1 from public.client_sessions c
            join public.client_devices d on d.device_id = c.device_id
            where c.session_id = private.session_id() and d.blocked)
          and (not exists (select 1 from public.shop_device_rules r where r.shop_id = p_shop and r.enabled)
            or exists (select 1 from public.client_sessions c
                 join public.device_approvals a on a.device_id = c.device_id and a.user_id = c.user_id
                 where c.session_id = private.session_id() and c.user_id = (select auth.uid())
                   and a.shop_id = p_shop and a.status = 'approved')))
         or private.is_developer());
$$;

create or replace function private.device_state(p_shop uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when private.is_developer() then 'ok'
    when private.device_blocked() or private.device_barred(p_shop) then 'blocked'
    when not exists (select 1 from public.shop_device_rules r where r.shop_id = p_shop and r.enabled) then 'ok'
    else coalesce((select case a.status when 'approved' then 'ok' else a.status end
      from public.client_sessions c
      join public.device_approvals a on a.device_id = c.device_id and a.user_id = c.user_id and a.shop_id = p_shop
      where c.session_id = private.session_id() and c.user_id = (select auth.uid())), 'unregistered') end;
$$;

create or replace function private.register_device(p_device text, p_platform text, p_label text, p_build integer, p_hardware text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := (select auth.uid()); s uuid := private.session_id(); v_hw text; m record; v_status text; v_by_dev boolean;
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if p_device is null or p_device !~ '^[A-Za-z0-9_-]{16,64}$' then
    raise exception 'bad device id' using errcode = '22023';
  end if;
  v_hw := case when p_hardware ~ '^[A-Za-z0-9_-]{8,64}$' then p_hardware end;
  insert into public.client_devices (device_id, user_id, email, platform, label, build, hardware_id)
  values (p_device, u, (select auth.jwt() ->> 'email'), left(p_platform, 40), left(p_label, 80), p_build, v_hw)
  on conflict (device_id) do update set user_id = excluded.user_id, email = excluded.email,
    platform = excluded.platform, label = excluded.label, build = excluded.build,
    hardware_id = coalesce(excluded.hardware_id, public.client_devices.hardware_id), last_seen = now();
  -- Reinstalled app on a blocked phone: the new random id is blocked too.
  if v_hw is not null then
    update public.client_devices d set blocked = true, blocked_reason = o.blocked_reason, blocked_at = now()
    from (select x.blocked_reason from public.client_devices x
          where x.hardware_id = v_hw and x.blocked and x.device_id <> p_device limit 1) o
    where d.device_id = p_device and not d.blocked;
  end if;
  if s is not null then
    insert into public.client_sessions (session_id, user_id, build, platform, device_id)
    values (s, u, coalesce(p_build, 0), left(p_platform, 40), p_device)
    on conflict (session_id) do update set device_id = excluded.device_id, user_id = excluded.user_id, seen_at = now();
  end if;
  if not private.is_developer() then
    for m in select x.shop_id, x.role from public.members x
             join public.shop_device_rules r on r.shop_id = x.shop_id and r.enabled
             where x.user_id = u and x.active loop
      if exists (select 1 from public.device_approvals a
                 where a.shop_id = m.shop_id and a.user_id = u and a.device_id = p_device) then continue; end if;
      -- Barred: refused as it is, and not one more line in the owner's list.
      if private.device_barred(m.shop_id) then continue; end if;
      v_status := 'pending'; v_by_dev := false;
      -- Same phone, reinstalled, refused before: still refused.
      if v_hw is not null then
        select a.status, a.by_developer into v_status, v_by_dev from public.device_approvals a
          join public.client_devices d on d.device_id = a.device_id
          where a.shop_id = m.shop_id and a.user_id = u and a.status = 'blocked' and d.hardware_id = v_hw
          order by a.by_developer desc limit 1;
        v_status := coalesce(v_status, 'pending'); v_by_dev := coalesce(v_by_dev, false);
      end if;
      -- The owner's very first device: otherwise a new shop could not start.
      if v_status = 'pending' and m.role = 'owner'
         and not exists (select 1 from public.device_approvals a
           join public.members x on x.user_id = a.user_id and x.shop_id = a.shop_id and x.role = 'owner'
           where a.shop_id = m.shop_id) then
        v_status := 'approved';
      end if;
      insert into public.device_approvals (shop_id, user_id, device_id, status, by_developer, decided_at)
      values (m.shop_id, u, p_device, v_status, v_by_dev, case when v_status <> 'pending' then now() end)
      on conflict do nothing;
      -- A browser that keeps clearing its data can't flood the owner's list.
      delete from public.device_approvals a where a.id in (
        select y.id from public.device_approvals y
        where y.shop_id = m.shop_id and y.user_id = u and y.status = 'pending'
        order by y.created_at desc, y.id offset 5);
    end loop;
  end if;
  -- 'blocked' stays false for old apps: access_status tells them right after.
  return jsonb_build_object('blocked', false);
end $$;

create or replace function private.decide_device(p_id uuid, p_approve boolean, p_dev boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_web boolean; a public.device_approvals; m public.members; r public.shop_device_rules; v_limit integer;
begin
  select * into a from public.device_approvals where id = p_id;
  if a.id is null then raise exception 'device not found' using errcode = 'P0002'; end if;
  -- One decision at a time per shop, so two taps can't pass the limit.
  perform pg_advisory_xact_lock(hashtextextended('devices:' || a.shop_id, 0));
  select * into a from public.device_approvals where id = p_id for update;
  select * into m from public.members x where x.shop_id = a.shop_id and x.user_id = a.user_id and x.active;
  if a.id is null or m.id is null then raise exception 'device not found' using errcode = 'P0002'; end if;
  select coalesce(d.platform, 'web') = 'web' into v_web from public.client_devices d where d.device_id = a.device_id;
  if not p_dev and p_approve and v_web and exists (select 1 from public.device_approvals x
       where x.shop_id = a.shop_id and x.user_id = a.user_id and x.barred and x.by_developer) then
    raise exception 'decided by the developer' using errcode = '42501';
  end if;
  if not p_dev then
    if a.by_developer or exists (select 1 from public.client_devices d where d.device_id = a.device_id and d.blocked) then raise exception 'decided by the developer' using errcode = '42501'; end if;
    if not p_approve and m.role = 'owner' and a.user_id <> (select auth.uid()) then
      raise exception 'not allowed' using errcode = '42501';
    end if;
    if not p_approve and exists (select 1 from public.client_sessions c
         where c.session_id = private.session_id() and c.device_id = a.device_id and c.user_id = a.user_id) then
      raise exception 'this device' using errcode = 'P0001';
    end if;
    if p_approve and a.status <> 'approved' then
      select * into r from public.shop_device_rules x where x.shop_id = a.shop_id;
      v_limit := case when m.role = 'owner' then r.owner_limit else r.staff_limit end;
      if v_limit is not null and (select count(*) from public.device_approvals x
           where x.shop_id = a.shop_id and x.user_id = a.user_id and x.status = 'approved') >= v_limit then
        raise exception 'device_limit_person' using errcode = 'P0001', detail = v_limit::text;
      end if;
      if r.shop_limit is not null and (select count(distinct x.device_id) from public.device_approvals x
           join public.members y on y.shop_id = x.shop_id and y.user_id = x.user_id and y.active
           where x.shop_id = a.shop_id and x.status = 'approved' and x.device_id <> a.device_id) >= r.shop_limit then
        raise exception 'device_limit_shop' using errcode = 'P0001', detail = r.shop_limit::text;
      end if;
    end if;
  end if;
  if p_dev and p_approve then -- the developer's yes also lifts his own device block
    update public.client_devices d set blocked = false, blocked_reason = null, blocked_at = null
    from public.client_devices x
    where x.device_id = a.device_id and d.blocked
      and (d.device_id = x.device_id or (x.hardware_id is not null and d.hardware_id = x.hardware_id));
  end if;
  if p_approve and v_web then -- the person may use a browser again
    update public.device_approvals x set barred = false
    from public.client_devices d
    where x.shop_id = a.shop_id and x.user_id = a.user_id and x.barred
      and d.device_id = x.device_id and coalesce(d.platform, 'web') = 'web';
  end if;
  -- Refusing a browser that was only waiting shuts that one alone, and nobody
  -- shuts out the account they are using.
  update public.device_approvals set status = case when p_approve then 'approved' else 'blocked' end,
    barred = not p_approve and (barred or a.status = 'approved') and a.user_id is distinct from (select auth.uid()),
    by_developer = p_dev and not p_approve, decided_by = (select auth.uid()), decided_at = now()
  where id = p_id;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 175 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
