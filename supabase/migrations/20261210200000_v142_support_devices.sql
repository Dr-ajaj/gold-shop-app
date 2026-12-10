-- v142 (2026-12-10, decision of the developer): two hub tools that need the
-- shop's server.
-- 1. «رسائل الدعم»: the shop owner writes to the developer from the app; the
--    developer answers from «قاعدة البيانات». One thread per shop.
-- 2. «حظر الأجهزة»: every app (1.3.13+) registers a random device id for its
--    session; the developer can block one device. A blocked device sees the
--    shop's data no more (is_member false) and access_status says why.
-- Old builds send no device id: they keep working and can't be blocked.

-- ---------- devices ----------
create table if not exists public.client_devices (
  device_id text primary key check (device_id ~ '^[A-Za-z0-9_-]{16,64}$'),
  user_id uuid references auth.users(id) on delete set null,
  email text,
  platform text,
  label text,
  build integer,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  blocked boolean not null default false,
  blocked_reason text,
  blocked_at timestamptz
);
alter table public.client_devices enable row level security;
revoke all on public.client_devices from anon, authenticated;
-- No policies: written by register_device(), read by admin_devices().

alter table public.client_sessions add column if not exists device_id text;

-- True when this session's device is blocked (never for the developer).
create or replace function private.device_blocked() returns boolean
language sql stable security definer set search_path = '' as $$
  select private.session_id() is not null
    and exists (select 1 from public.client_sessions c
                join public.client_devices d on d.device_id = c.device_id
                where c.session_id = private.session_id() and d.blocked)
    and not private.is_developer();
$$;

create or replace function private.register_device(p_device text, p_platform text, p_label text, p_build integer)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare u uuid := (select auth.uid()); s uuid := private.session_id(); d public.client_devices;
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if p_device is null or p_device !~ '^[A-Za-z0-9_-]{16,64}$' then
    raise exception 'bad device id' using errcode = '22023';
  end if;
  insert into public.client_devices (device_id, user_id, email, platform, label, build)
  values (p_device, u, (select auth.jwt() ->> 'email'), left(p_platform, 40), left(p_label, 80), p_build)
  on conflict (device_id) do update set user_id = excluded.user_id, email = excluded.email,
    platform = excluded.platform, label = excluded.label, build = excluded.build, last_seen = now()
  returning * into d;
  if s is not null then
    update public.client_sessions set device_id = p_device where session_id = s;
    if not found then
      insert into public.client_sessions (session_id, user_id, build, platform, device_id)
      values (s, u, coalesce(p_build, 0), left(p_platform, 40), p_device)
      on conflict (session_id) do update set device_id = excluded.device_id;
    end if;
  end if;
  return jsonb_build_object('blocked', d.blocked and not private.is_developer(), 'reason', d.blocked_reason);
end $$;

create or replace function private.admin_devices()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(to_jsonb(d) - 'user_id' order by d.last_seen desc)
    from public.client_devices d), '[]'::jsonb);
end $$;

create or replace function private.admin_set_device_block(p_device text, p_blocked boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare d public.client_devices;
begin
  perform private.require_developer();
  update public.client_devices set blocked = p_blocked,
    blocked_reason = case when p_blocked then nullif(trim(p_reason), '') else null end,
    blocked_at = case when p_blocked then now() else null end
  where device_id = p_device returning * into d;
  if not found then raise exception 'device not found' using errcode = 'P0002'; end if;
  return to_jsonb(d) - 'user_id';
end $$;

-- A blocked device is no member of any shop (all RLS reads/writes stop).
create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and private.member_in_date(m.access_until))
    and private.license_ok(p_shop)
    and not private.device_blocked();
$$;

-- access_status (v134) + «هالجهاز محظور» for a blocked device (the app
-- already shows the developer-block screen with the reason).
create or replace function private.access_status()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer(); j public.join_requests; v_shop text; v_grace timestamptz; v_theme text;
  v_support boolean; v_dev_blocked boolean := false; v_dev_reason text;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  begin
    perform private.touch_presence();
  exception when others then
    null; -- never break access_status
  end;
  if private.device_blocked() then
    v_dev_blocked := true;
    select d.blocked_reason into v_dev_reason from public.client_sessions c
      join public.client_devices d on d.device_id = c.device_id where c.session_id = private.session_id();
  end if;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is null then
    select * into j from public.join_requests x where x.user_id = (select auth.uid()) and x.approved_at is null;
    if j.user_id is not null then select s.name_ar into v_shop from public.shops s where s.id = j.shop_id; end if;
    if v_dev then
      select s.active_theme, s.support_numbers_visible into v_theme, v_support from public.shops s order by s.customer_no limit 1;
    end if;
  else
    select s.lock_grace_until into v_grace from public.shops s where s.id = m.shop_id and s.lock_grace_until > now();
    select s.active_theme, s.support_numbers_visible into v_theme, v_support from public.shops s where s.id = m.shop_id;
  end if;
  return jsonb_build_object(
    'developer', v_dev,
    'member', case when m.id is null then null else to_jsonb(m) end,
    'blocked', coalesce(m.blocked_by_developer, false) or v_dev_blocked,
    'blocked_reason', case when v_dev_blocked
      then 'هالجهاز محظور من المطوّر' || coalesce(' (' || v_dev_reason || ')', '')
      else m.blocked_reason end,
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

-- ---------- support messages ----------
create table if not exists public.support_messages (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  user_id uuid,
  email text,
  body text not null check (length(trim(body)) between 1 and 2000),
  from_developer boolean not null default false,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists support_messages_shop_idx on public.support_messages (shop_id, created_at desc);
alter table public.support_messages enable row level security;
revoke all on public.support_messages from anon, authenticated;
-- No policies: only through the functions below.

create or replace function private.support_send(p_shop uuid, p_body text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.support_messages;
begin
  if not (private.has_role(p_shop, array['owner']) and private.is_member(p_shop)) then
    raise exception 'owner only' using errcode = '42501';
  end if;
  if (select count(*) from public.support_messages x where x.shop_id = p_shop and not x.from_developer
        and x.created_at > now() - interval '1 hour') >= 20 then
    raise exception 'too many messages' using errcode = '54000';
  end if;
  insert into public.support_messages (shop_id, user_id, email, body)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), trim(p_body))
  returning * into r;
  return to_jsonb(r) - 'user_id';
end $$;

create or replace function private.support_thread(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not (private.has_role(p_shop, array['owner']) and private.is_member(p_shop)) then
    raise exception 'owner only' using errcode = '42501';
  end if;
  update public.support_messages set read_at = now()
   where shop_id = p_shop and from_developer and read_at is null;
  return coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' order by x.created_at) from (
    select * from public.support_messages m where m.shop_id = p_shop order by m.created_at desc limit 200) x), '[]'::jsonb);
end $$;

create or replace function private.admin_support_inbox()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' order by x.created_at) from (
    select m.*, s.name_ar as shop_name from public.support_messages m join public.shops s on s.id = m.shop_id
    order by m.created_at desc limit 300) x), '[]'::jsonb);
end $$;

create or replace function private.admin_support_reply(p_shop uuid, p_body text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.support_messages;
begin
  perform private.require_developer();
  update public.support_messages set read_at = now()
   where shop_id = p_shop and not from_developer and read_at is null;
  insert into public.support_messages (shop_id, user_id, email, body, from_developer)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), trim(p_body), true)
  returning * into r;
  return to_jsonb(r) - 'user_id';
end $$;

revoke execute on all functions in schema private from public, anon;
grant execute on all functions in schema private to authenticated;

-- ---------- public wrappers (security invoker) ----------
create or replace function public.register_device(p_device text, p_platform text default null, p_label text default null, p_build integer default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.register_device(p_device, p_platform, p_label, p_build); $$;
create or replace function public.admin_devices() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_devices(); $$;
create or replace function public.admin_set_device_block(p_device text, p_blocked boolean, p_reason text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_device_block(p_device, p_blocked, p_reason); $$;
create or replace function public.support_send(p_shop uuid, p_body text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_send(p_shop, p_body); $$;
create or replace function public.support_thread(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_thread(p_shop); $$;
create or replace function public.admin_support_inbox() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_inbox(); $$;
create or replace function public.admin_support_reply(p_shop uuid, p_body text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_reply(p_shop, p_body); $$;

do $$
declare f text;
begin
  foreach f in array array[
    'register_device(text,text,text,integer)', 'admin_devices()', 'admin_set_device_block(text,boolean,text)',
    'support_send(uuid,text)', 'support_thread(uuid)', 'admin_support_inbox()', 'admin_support_reply(uuid,text)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
