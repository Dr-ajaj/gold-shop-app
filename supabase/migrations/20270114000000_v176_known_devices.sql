-- v176 (2026-12-26, the developer's ask): turning the device protection on
-- recognises who is already there, with nothing for them to do first.
-- * A signed-in browser that updates to the build with a lasting id keeps the
--   decision it had (same sign-in = same browser).
-- * Turning on also lets in devices left waiting earlier but used since.
-- Safe to paste twice. Deletes no records.
create or replace function private.register_device(p_device text, p_platform text, p_label text, p_build integer, p_hardware text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := (select auth.uid()); s uuid := private.session_id(); v_hw text; m record; v_status text; v_by_dev boolean; v_old text;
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
  -- A browser on the old build took a new id on every load. The same sign-in
  -- means the same browser, so its decision follows it to the new id.
  if s is not null and coalesce(p_platform, 'web') = 'web' then
    select c.device_id into v_old from public.client_sessions c
      join public.client_devices d on d.device_id = c.device_id and coalesce(d.platform, 'web') = 'web'
      where c.session_id = s and c.user_id = u and c.device_id <> p_device;
    if v_old is not null then
      update public.client_devices d set blocked = true, blocked_reason = o.blocked_reason, blocked_at = now()
      from public.client_devices o where o.device_id = v_old and o.blocked and d.device_id = p_device and not d.blocked;
      update public.device_approvals x set device_id = p_device
      where x.user_id = u and x.device_id = v_old
        and not exists (select 1 from public.device_approvals y
          where y.shop_id = x.shop_id and y.user_id = u and y.device_id = p_device);
    end if;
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

create or replace function private.admin_set_device_rules(p_shop uuid, p_enabled boolean, p_owner_limit integer, p_staff_limit integer, p_shop_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_was boolean; v_since timestamptz;
begin
  perform private.require_developer();
  perform pg_advisory_xact_lock(hashtextextended('devices:' || p_shop, 0));
  select r.enabled, r.updated_at into v_was, v_since from public.shop_device_rules r where r.shop_id = p_shop;
  insert into public.shop_device_rules (shop_id, enabled, owner_limit, staff_limit, shop_limit)
  values (p_shop, coalesce(p_enabled, false), p_owner_limit, p_staff_limit, p_shop_limit)
  on conflict (shop_id) do update set enabled = excluded.enabled, owner_limit = excluded.owner_limit,
    staff_limit = excluded.staff_limit, shop_limit = excluded.shop_limit, updated_at = now();
  if coalesce(p_enabled, false) and not coalesce(v_was, false) then
    insert into public.device_approvals (shop_id, user_id, device_id, status, decided_by, decided_at)
    select distinct m.shop_id, m.user_id, d.device_id, 'approved', (select auth.uid()), now()
    from public.members m
    join public.client_sessions c on c.user_id = m.user_id
    join public.client_devices d on d.device_id = c.device_id
    where m.shop_id = p_shop and m.active and not d.blocked
      and greatest(c.seen_at, d.last_seen) > now() - interval '30 days'
    on conflict do nothing;
    -- Still waiting from an earlier time it was on, but used since it was off.
    update public.device_approvals a set status = 'approved', decided_by = (select auth.uid()), decided_at = now()
    from public.client_devices d
    where a.shop_id = p_shop and a.status = 'pending' and d.device_id = a.device_id and not d.blocked
      and (d.last_seen > v_since or exists (select 1 from public.client_sessions c
        where c.device_id = a.device_id and c.user_id = a.user_id and c.seen_at > v_since));
  end if;
  return private.admin_shop_devices(p_shop);
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 176 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
