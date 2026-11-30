-- v1.1: developer (super-admin) control, login tracking, member blocks, per-shop license.
--
-- * public.developers: e-mails with developer access (not shop members, never in the staff list).
-- * Developer work goes through public.* RPC wrappers (security invoker) that call
--   security-definer implementations in the non-API `private` schema; each checks
--   private.is_developer() first.
-- * Shop owners can never undo a developer block or change the license (triggers).
-- * Blocked members and shops with an inactive/expired license lose RLS access
--   (private.is_member / private.has_role); their data is untouched.

-- ---------- tables ----------
create table public.developers (
  email text primary key check (email = lower(email)),
  created_at timestamptz not null default now()
);
alter table public.developers enable row level security;
insert into public.developers (email) values ('dr.mohammedajaj@gmail.com');

alter table public.members
  add column blocked_by_developer boolean not null default false,
  add column blocked_reason text,
  add column blocked_at timestamptz;

alter table public.shops
  add column license_type text not null default 'permanent' check (license_type in ('permanent','until')),
  add column license_until date,
  add column license_active boolean not null default true,
  add column license_note text,
  add constraint shops_license_until_chk check (license_type = 'permanent' or license_until is not null);

create table public.auth_events (
  id uuid primary key default gen_random_uuid(),
  at timestamptz not null default now(),
  user_id uuid,
  email text,
  provider text not null check (provider in ('google','email','other')),
  platform text,
  device text,
  app_version text,
  outcome text not null check (outcome in ('success','denied_not_member','denied_blocked','denied_license')),
  developer boolean not null default false,
  shop_id uuid,
  member_id uuid,
  detail text
);
create index auth_events_at_idx on public.auth_events (at desc);
create index auth_events_email_idx on public.auth_events (lower(email), at desc);
alter table public.auth_events enable row level security;
revoke all on public.developers, public.auth_events from anon;

-- ---------- helpers ----------
create or replace function private.is_developer()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users u join public.developers d on d.email = lower(u.email)
    where u.id = (select auth.uid()) and u.email_confirmed_at is not null);
$$;

create or replace function private.is_developer_email(p_email text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.developers d where d.email = lower(trim(p_email)));
$$;

-- License usable today (Damascus date, until-date inclusive).
create or replace function private.license_ok(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.shops s where s.id = p_shop and s.license_active
    and (s.license_type = 'permanent' or s.license_until >= (now() at time zone 'Asia/Damascus')::date));
$$;

-- Membership now also requires: not blocked by the developer, shop license usable.
create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer)
    and private.license_ok(p_shop);
$$;

create or replace function private.has_role(p_shop uuid, p_roles text[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and m.role = any (p_roles))
    and private.license_ok(p_shop);
$$;

-- ---------- guards (owners cannot override the developer) ----------
create or replace function private.guard_member_block() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_developer() then return coalesce(new, old); end if;
  if tg_op = 'INSERT' then
    if new.blocked_by_developer or new.blocked_reason is not null or new.blocked_at is not null then
      raise exception 'only the developer can block members' using errcode = '42501';
    end if;
    if private.is_developer_email(new.email) then
      raise exception 'reserved e-mail' using errcode = '42501';
    end if;
    return new;
  end if;
  if tg_op = 'DELETE' then
    if old.blocked_by_developer then
      raise exception 'member is blocked by the developer' using errcode = '42501';
    end if;
    return old;
  end if;
  if (new.blocked_by_developer, new.blocked_reason, new.blocked_at)
     is distinct from (old.blocked_by_developer, old.blocked_reason, old.blocked_at) then
    raise exception 'only the developer can block or unblock members' using errcode = '42501';
  end if;
  if old.blocked_by_developer and (lower(new.email) <> lower(old.email)
       or (old.user_id is not null and new.user_id is distinct from old.user_id)) then
    raise exception 'member is blocked by the developer' using errcode = '42501';
  end if;
  if lower(new.email) <> lower(old.email) and private.is_developer_email(new.email) then
    raise exception 'reserved e-mail' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger members_guard_block before insert or update or delete on public.members
  for each row execute function private.guard_member_block();

create or replace function private.guard_license() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.license_type, new.license_until, new.license_active, new.license_note)
     is distinct from (old.license_type, old.license_until, old.license_active, old.license_note)
     and not private.is_developer() then
    raise exception 'only the developer can change the license' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger shops_guard_license before update on public.shops
  for each row execute function private.guard_license();

-- ---------- RLS ----------
create policy developers_select on public.developers for select to authenticated
  using ((select private.is_developer()));
create policy auth_events_select on public.auth_events for select to authenticated
  using ((select private.is_developer()));

-- ---------- app RPCs (any signed-in user) ----------
create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active, 'note', s.license_note)
  from public.shops s where s.id = p_shop;
$$;

-- Who am I for this project: developer flag, my member row (blocked or not), license of its shop.
create or replace function private.access_status()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer();
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  return jsonb_build_object(
    'developer', v_dev,
    'member', case when m.id is null then null else to_jsonb(m) end,
    'blocked', coalesce(m.blocked_by_developer, false),
    'blocked_reason', m.blocked_reason,
    'license', case when m.id is null then null else private.license_json(m.shop_id) end,
    'today', (now() at time zone 'Asia/Damascus')::date);
end $$;

-- Records a sign-in; the outcome is decided here, not by the client.
create or replace function private.log_auth_event(p_provider text, p_platform text, p_device text, p_app_version text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := (select auth.uid()); v_email text; m public.members; v_dev boolean := private.is_developer();
  v_outcome text;
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  select email into v_email from auth.users where id = u;
  select * into m from public.members x where x.user_id = u
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  v_outcome := case
    when m.id is not null and m.blocked_by_developer then 'denied_blocked'
    when m.id is not null and m.active and not private.license_ok(m.shop_id) and not v_dev then 'denied_license'
    when m.id is not null and m.active then 'success'
    when v_dev then 'success'
    else 'denied_not_member' end;
  insert into public.auth_events (user_id, email, provider, platform, device, app_version, outcome, developer, shop_id, member_id)
  values (u, v_email,
    case when p_provider in ('google','email') then p_provider else 'other' end,
    left(p_platform, 40), left(p_device, 120), left(p_app_version, 20), v_outcome, v_dev, m.shop_id, m.id);
  return jsonb_build_object('outcome', v_outcome);
end $$;

-- ---------- developer RPCs ----------
create or replace function private.require_developer() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_developer() then raise exception 'developer only' using errcode = '42501'; end if;
end $$;

create or replace function private.admin_shops()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(private.license_json(s.id) order by s.customer_no) from public.shops s), '[]'::jsonb);
end $$;

create or replace function private.admin_set_license(p_shop uuid, p_type text, p_until date, p_active boolean, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.shops set license_type = p_type,
    license_until = case when p_type = 'until' then p_until else null end,
    license_active = p_active, license_note = nullif(trim(p_note), '')
  where id = p_shop;
  if not found then raise exception 'shop not found' using errcode = 'P0002'; end if;
  return private.license_json(p_shop);
end $$;

create or replace function private.admin_members(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((
    select jsonb_agg(to_jsonb(m) || jsonb_build_object(
      'added_by_email', (select u.email from auth.users u where u.id = m.added_by),
      'last_login_at', (select max(e.at) from public.auth_events e
                        where e.outcome = 'success' and (e.member_id = m.id or (m.user_id is not null and e.user_id = m.user_id)))
    ) order by m.created_at)
    from public.members m where m.shop_id = p_shop), '[]'::jsonb);
end $$;

create or replace function private.admin_set_block(p_member uuid, p_blocked boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.members;
begin
  perform private.require_developer();
  update public.members set blocked_by_developer = p_blocked,
    blocked_reason = case when p_blocked then nullif(trim(p_reason), '') else null end,
    blocked_at = case when p_blocked then now() else null end
  where id = p_member returning * into r;
  if r.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  return to_jsonb(r);
end $$;

-- Insert (p_member null) or update a member of p_shop.
create or replace function private.admin_save_member(p_shop uuid, p_member uuid, p_email text, p_role text, p_active boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.members;
begin
  perform private.require_developer();
  if private.is_developer_email(p_email) then raise exception 'reserved e-mail' using errcode = '42501'; end if;
  if p_member is null then
    insert into public.members (shop_id, email, role, active, added_by)
    values (p_shop, lower(trim(p_email)), p_role, coalesce(p_active, true), (select auth.uid()))
    returning * into r;
  else
    update public.members set email = lower(trim(p_email)), role = p_role, active = coalesce(p_active, active)
    where id = p_member and shop_id = p_shop returning * into r;
    if r.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  end if;
  return to_jsonb(r);
end $$;

create or replace function private.admin_remove_member(p_member uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  delete from public.members where id = p_member;
end $$;

create or replace function private.admin_activity(p_shop uuid, p_limit integer)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(to_jsonb(a) order by a.at desc) from (
    select * from public.activity_log where shop_id = p_shop order by at desc limit least(coalesce(p_limit, 200), 1000)) a), '[]'::jsonb);
end $$;

revoke execute on all functions in schema private from public, anon;
grant execute on all functions in schema private to authenticated;

-- ---------- public API wrappers (security invoker) ----------
create or replace function public.access_status() returns jsonb
language sql security invoker set search_path = '' as $$ select private.access_status(); $$;
create or replace function public.log_auth_event(p_provider text, p_platform text default null, p_device text default null, p_app_version text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.log_auth_event(p_provider, p_platform, p_device, p_app_version); $$;
create or replace function public.admin_shops() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_shops(); $$;
create or replace function public.admin_set_license(p_shop uuid, p_type text, p_until date, p_active boolean, p_note text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_license(p_shop, p_type, p_until, p_active, p_note); $$;
create or replace function public.admin_members(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_members(p_shop); $$;
create or replace function public.admin_set_block(p_member uuid, p_blocked boolean, p_reason text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_block(p_member, p_blocked, p_reason); $$;
create or replace function public.admin_save_member(p_shop uuid, p_member uuid, p_email text, p_role text, p_active boolean default true) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_save_member(p_shop, p_member, p_email, p_role, p_active); $$;
create or replace function public.admin_remove_member(p_member uuid) returns void
language sql security invoker set search_path = '' as $$ select private.admin_remove_member(p_member); $$;
create or replace function public.admin_activity(p_shop uuid, p_limit integer default 200) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_activity(p_shop, p_limit); $$;

do $$
declare f text;
begin
  foreach f in array array[
    'access_status()', 'log_auth_event(text,text,text,text)', 'admin_shops()',
    'admin_set_license(uuid,text,date,boolean,text)', 'admin_members(uuid)',
    'admin_set_block(uuid,boolean,text)', 'admin_save_member(uuid,uuid,text,text,boolean)',
    'admin_remove_member(uuid)', 'admin_activity(uuid,integer)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Default license for the shops that exist: permanent, active (column defaults).
-- The developer is not a shop member (was added as a temporary owner).
delete from public.members where lower(email) in (select email from public.developers);
