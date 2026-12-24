-- v157 (2026-12-24, approved by the developer): «حماية الأجهزة».
-- * Per shop switch (off by default, developer only). While it is off nothing
--   changes. While it is on, an account opens the shop only from a device
--   (installed app or browser) the owner or the developer approved: cleared
--   browser data, another browser or another phone starts as «pending».
-- * Turning it on approves the devices members used in the last 30 days, so
--   nobody working today is locked out. Apps older than 1.3.13 send no device
--   id and stay out until updated: admin_device_rules() counts them first.
-- * Device limits per owner, per employee and per shop (null = no limit). The
--   developer may go over them.
-- * The owner can lock an employee's account on every device
--   (members.locked_by_owner). A developer block always outranks the owner.
-- * Installed Android apps also send a hardware id: a blocked device stays
--   blocked after a reinstall.
-- The check sits in is_member()/has_role(), which every policy and owner RPC
-- uses, so it holds on the server whatever the app shows.
-- Safe to paste twice. Deletes nothing.

-- ---------- tables ----------
create table if not exists public.shop_device_rules (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  enabled boolean not null default false,
  owner_limit integer check (owner_limit >= 1),
  staff_limit integer check (staff_limit >= 1),
  shop_limit integer check (shop_limit >= 1),
  updated_at timestamptz not null default now()
);
create table if not exists public.device_approvals (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id text not null references public.client_devices(device_id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','approved','blocked')),
  by_developer boolean not null default false,
  decided_by uuid,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  unique (shop_id, user_id, device_id)
);
alter table public.shop_device_rules enable row level security;
alter table public.device_approvals enable row level security;
revoke all on public.shop_device_rules, public.device_approvals from anon, authenticated;
-- No policies: only through the functions below.

alter table public.client_devices add column if not exists hardware_id text;
create index if not exists client_devices_hardware_idx on public.client_devices (hardware_id) where hardware_id is not null;
alter table public.members add column if not exists locked_by_owner boolean not null default false;

-- An owner's own account is never locked this way; only an owner or the
-- developer gets past the members policies to change the column.
create or replace function private.guard_owner_lock() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.locked_by_owner and new.role = 'owner' then
    raise exception 'an owner cannot be locked' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists members_guard_owner_lock on public.members;
create trigger members_guard_owner_lock before insert or update on public.members
  for each row execute function private.guard_owner_lock();

-- ---------- the gate ----------
-- Written inline in both functions: they run once per row (see v156).
create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and not m.locked_by_owner and private.member_in_date(m.access_until))
    and private.license_ok(p_shop)
    and ((not exists (select 1 from public.client_sessions c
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
    and ((not exists (select 1 from public.client_sessions c
            join public.client_devices d on d.device_id = c.device_id
            where c.session_id = private.session_id() and d.blocked)
          and (not exists (select 1 from public.shop_device_rules r where r.shop_id = p_shop and r.enabled)
            or exists (select 1 from public.client_sessions c
                 join public.device_approvals a on a.device_id = c.device_id and a.user_id = c.user_id
                 where c.session_id = private.session_id() and c.user_id = (select auth.uid())
                   and a.shop_id = p_shop and a.status = 'approved')))
         or private.is_developer());
$$;

-- What the app shows: ok | blocked | pending | unregistered (no device id yet).
create or replace function private.device_state(p_shop uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when private.is_developer() then 'ok'
    when private.device_blocked() then 'blocked'
    when not exists (select 1 from public.shop_device_rules r where r.shop_id = p_shop and r.enabled) then 'ok'
    else coalesce((select case a.status when 'approved' then 'ok' else a.status end
      from public.client_sessions c
      join public.device_approvals a on a.device_id = c.device_id and a.user_id = c.user_id and a.shop_id = p_shop
      where c.session_id = private.session_id() and c.user_id = (select auth.uid())), 'unregistered') end;
$$;

-- ---------- registering a device ----------
drop function if exists public.register_device(text, text, text, integer);
drop function if exists private.register_device(text, text, text, integer);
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

-- ---------- access_status (v142) + device state + owner lock ----------
create or replace function private.access_status()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer(); j public.join_requests; v_shop text; v_grace timestamptz; v_theme text;
  v_support boolean; v_state text := 'ok'; v_reason text; v_member jsonb;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  begin
    perform private.touch_presence();
    -- A session in use must not lose its device to storage_cleanup().
    update public.client_sessions set seen_at = now()
      where session_id = private.session_id() and seen_at < now() - interval '1 hour';
  exception when others then
    null; -- never break access_status
  end;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is null then
    if private.device_blocked() then v_state := 'blocked'; end if;
    select * into j from public.join_requests x where x.user_id = (select auth.uid()) and x.approved_at is null;
    if j.user_id is not null then select s.name_ar into v_shop from public.shops s where s.id = j.shop_id; end if;
    if v_dev then
      select s.active_theme, s.support_numbers_visible into v_theme, v_support from public.shops s order by s.customer_no limit 1;
    end if;
  else
    select s.lock_grace_until into v_grace from public.shops s where s.id = m.shop_id and s.lock_grace_until > now();
    select s.active_theme, s.support_numbers_visible into v_theme, v_support from public.shops s where s.id = m.shop_id;
    v_state := case when m.locked_by_owner and not v_dev then 'owner_locked' else private.device_state(m.shop_id) end;
  end if;
  v_reason := case v_state
    when 'blocked' then 'هالجهاز محظور' || coalesce(' (' || (
      select d.blocked_reason from public.client_sessions c join public.client_devices d on d.device_id = c.device_id
      where c.session_id = private.session_id()) || ')', '')
    when 'pending' then 'هالجهاز جديد وناطر موافقة صاحب المحل'
    when 'unregistered' then 'لازم تحدّث التطبيق ليتعرّف على هالجهاز'
    when 'owner_locked' then 'صاحب المحل قفل هالحساب' end;
  if m.id is not null then
    v_member := to_jsonb(m);
    -- Apps before 1.3.28 only look at the member row: they show the block
    -- screen with this reason instead of an empty shop.
    if v_state <> 'ok' and not m.blocked_by_developer then
      v_member := v_member || jsonb_build_object('blocked_by_developer', true, 'blocked_reason', v_reason);
    end if;
  end if;
  return jsonb_build_object(
    'developer', v_dev,
    'member', v_member,
    'device_state', v_state,
    'blocked', coalesce(m.blocked_by_developer, false) or v_state <> 'ok',
    'blocked_reason', case when coalesce(m.blocked_by_developer, false) then m.blocked_reason else v_reason end,
    'license', case when m.id is null then null else private.license_json(m.shop_id) end,
    'today', (now() at time zone 'Asia/Damascus')::date,
    'lock_grace_until', v_grace,
    'active_theme', v_theme,
    'support_numbers_visible', coalesce(v_support, false),
    'join_request', case when j.user_id is null then null else jsonb_build_object(
      'shop_name', v_shop, 'requested_at', j.requested_at, 'rejected', j.rejected_at is not null) end,
    'rejected', m.id is null and j.user_id is null
      and exists (select 1 from public.signup_rejections r where r.user_id = (select auth.uid())));
end $$;

-- ---------- lists and decisions ----------
create or replace function private.devices_json(p_shop uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'enabled', coalesce((select r.enabled from public.shop_device_rules r where r.shop_id = p_shop), false),
    'owner_limit', (select r.owner_limit from public.shop_device_rules r where r.shop_id = p_shop),
    'staff_limit', (select r.staff_limit from public.shop_device_rules r where r.shop_id = p_shop),
    'shop_limit', (select r.shop_limit from public.shop_device_rules r where r.shop_id = p_shop),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('member_id', m.id, 'email', m.email,
        'locked', m.locked_by_owner, 'by_developer', m.blocked_by_developer) order by m.email)
      from public.members m where m.shop_id = p_shop and m.active and m.role <> 'owner'
        and not private.is_developer_email(m.email)), '[]'::jsonb),
    -- device_id itself is never listed: knowing it is what makes a device.
    'devices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'member_id', m.id, 'email', m.email, 'role', m.role,
        'platform', d.platform, 'label', d.label, 'status', case when d.blocked then 'blocked' else a.status end,
        'by_developer', a.by_developer or d.blocked, 'created_at', a.created_at, 'last_seen', d.last_seen,
        'current', exists (select 1 from public.client_sessions c
           where c.session_id = private.session_id() and c.device_id = a.device_id and c.user_id = a.user_id))
        order by (a.status = 'pending') desc, a.created_at desc)
      from public.device_approvals a
      join public.members m on m.shop_id = a.shop_id and m.user_id = a.user_id and m.active
      join public.client_devices d on d.device_id = a.device_id
      where a.shop_id = p_shop and not private.is_developer_email(m.email)), '[]'::jsonb));
$$;

create or replace function private.decide_device(p_id uuid, p_approve boolean, p_dev boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare a public.device_approvals; m public.members; r public.shop_device_rules; v_limit integer;
begin
  select * into a from public.device_approvals where id = p_id;
  if a.id is null then raise exception 'device not found' using errcode = 'P0002'; end if;
  -- One decision at a time per shop, so two taps can't pass the limit.
  perform pg_advisory_xact_lock(hashtextextended('devices:' || a.shop_id, 0));
  select * into a from public.device_approvals where id = p_id for update;
  select * into m from public.members x where x.shop_id = a.shop_id and x.user_id = a.user_id and x.active;
  if a.id is null or m.id is null then raise exception 'device not found' using errcode = 'P0002'; end if;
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
  update public.device_approvals set status = case when p_approve then 'approved' else 'blocked' end,
    by_developer = p_dev and not p_approve, decided_by = (select auth.uid()), decided_at = now()
  where id = p_id;
end $$;

create or replace function private.require_shop_owner(p_shop uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_shop is null or not private.has_role(p_shop, array['owner']) then
    raise exception 'owner only' using errcode = '42501';
  end if;
end $$;

create or replace function private.owner_devices(p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_shop_owner(p_shop);
  return private.devices_json(p_shop);
end $$;

create or replace function private.owner_decide_device(p_id uuid, p_approve boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_shop uuid;
begin
  select a.shop_id into v_shop from public.device_approvals a where a.id = p_id;
  perform private.require_shop_owner(v_shop);
  perform private.decide_device(p_id, coalesce(p_approve, false), false);
  return private.devices_json(v_shop);
end $$;

create or replace function private.owner_lock_member(p_member uuid, p_locked boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.members;
begin
  select * into m from public.members x where x.id = p_member;
  perform private.require_shop_owner(m.shop_id);
  if m.role = 'owner' then raise exception 'an owner cannot be locked' using errcode = '42501'; end if;
  update public.members set locked_by_owner = coalesce(p_locked, false) where id = p_member;
  return private.devices_json(m.shop_id);
end $$;

create or replace function private.admin_shop_devices(p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return private.devices_json(p_shop) || jsonb_build_object(
    -- Members seen in the last 30 days whose app sends no device id: they
    -- would be locked out by turning the protection on.
    'without_device', (select count(*) from public.members m
      join public.client_presence p on p.user_id = m.user_id and p.last_seen > now() - interval '30 days'
      where m.shop_id = p_shop and m.active and not private.is_developer_email(m.email)
        and not exists (select 1 from public.client_sessions c
          where c.user_id = m.user_id and c.device_id is not null and c.seen_at > now() - interval '30 days')));
end $$;

create or replace function private.admin_decide_device(p_id uuid, p_approve boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_shop uuid;
begin
  perform private.require_developer();
  select a.shop_id into v_shop from public.device_approvals a where a.id = p_id;
  perform private.decide_device(p_id, coalesce(p_approve, false), true);
  return private.admin_shop_devices(v_shop);
end $$;

create or replace function private.admin_set_device_rules(p_shop uuid, p_enabled boolean, p_owner_limit integer, p_staff_limit integer, p_shop_limit integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_was boolean;
begin
  perform private.require_developer();
  perform pg_advisory_xact_lock(hashtextextended('devices:' || p_shop, 0));
  select r.enabled into v_was from public.shop_device_rules r where r.shop_id = p_shop;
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
  end if;
  return private.admin_shop_devices(p_shop);
end $$;

-- «حظر الأجهزة» of the hub (v142): the same phone under every id it had.
create or replace function private.admin_set_device_block(p_device text, p_blocked boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d public.client_devices;
begin
  perform private.require_developer();
  select * into d from public.client_devices where device_id = p_device;
  if not found then raise exception 'device not found' using errcode = 'P0002'; end if;
  update public.client_devices set blocked = p_blocked,
    blocked_reason = case when p_blocked then nullif(trim(p_reason), '') else null end,
    blocked_at = case when p_blocked then now() else null end
  where device_id = p_device or (d.hardware_id is not null and hardware_id = d.hardware_id);
  select * into d from public.client_devices where device_id = p_device;
  return to_jsonb(d) - 'user_id';
end $$;

-- ---------- grants + public wrappers (security invoker) ----------
-- By name, never «all functions in schema private»: that would reopen the
-- helpers earlier migrations closed.
do $$
declare f text;
begin
  foreach f in array array[
    'is_member(uuid)', 'has_role(uuid,text[])', 'device_state(uuid)', 'access_status()', 'require_shop_owner(uuid)',
    'register_device(text,text,text,integer,text)', 'owner_devices(uuid)', 'owner_decide_device(uuid,boolean)',
    'owner_lock_member(uuid,boolean)', 'admin_shop_devices(uuid)', 'admin_decide_device(uuid,boolean)',
    'admin_set_device_rules(uuid,boolean,integer,integer,integer)', 'admin_set_device_block(text,boolean,text)']
  loop
    execute format('revoke execute on function private.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
  end loop;
  -- Building blocks: only the checked functions above call them.
  foreach f in array array['devices_json(uuid)', 'decide_device(uuid,boolean,boolean)', 'guard_owner_lock()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
end $$;

create or replace function public.register_device(p_device text, p_platform text default null, p_label text default null, p_build integer default null, p_hardware text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.register_device(p_device, p_platform, p_label, p_build, p_hardware); $$;
create or replace function public.owner_devices(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.owner_devices(p_shop); $$;
create or replace function public.owner_decide_device(p_id uuid, p_approve boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.owner_decide_device(p_id, p_approve); $$;
create or replace function public.owner_lock_member(p_member uuid, p_locked boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.owner_lock_member(p_member, p_locked); $$;
create or replace function public.admin_shop_devices(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_shop_devices(p_shop); $$;
create or replace function public.admin_decide_device(p_id uuid, p_approve boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_decide_device(p_id, p_approve); $$;
create or replace function public.admin_set_device_rules(p_shop uuid, p_enabled boolean, p_owner_limit integer default null, p_staff_limit integer default null, p_shop_limit integer default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_device_rules(p_shop, p_enabled, p_owner_limit, p_staff_limit, p_shop_limit); $$;

do $$
declare f text;
begin
  foreach f in array array[
    'register_device(text,text,text,integer,text)', 'owner_devices(uuid)', 'owner_decide_device(uuid,boolean)',
    'owner_lock_member(uuid,boolean)', 'admin_shop_devices(uuid)', 'admin_decide_device(uuid,boolean)',
    'admin_set_device_rules(uuid,boolean,integer,integer,integer)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';
