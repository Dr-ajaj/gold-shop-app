-- Developer-only «المتصلين» (who is online).
--
-- The installed apps (1.3.0 and older) already call access_status() as a
-- POST rpc at start / resume and every ~5 minutes while open, so presence is
-- recorded there — no app update needed:
--
-- * public.client_presence: one row per signed-in user (last_seen, the
--   session, its build / platform from client_sessions). RLS on, no
--   policies: read only through admin_presence().
-- * private.access_status() is now VOLATILE (it writes) and upserts the
--   caller's row. The write sits in its own begin/exception block, so a
--   failure there can never break access_status. The returned JSON is
--   exactly the one of 20261202300000_v130_seasonal_theme.sql.
--   (public.access_status() is already VOLATILE — no volatility given —
--   so PostgREST runs it read-write.)
-- * admin_presence(): developer only. Every member of every shop and every
--   pending account (same rule as admin_pending_users) with e-mail, role,
--   last_seen, build, platform, online (seen in the last 6 minutes).
--
-- Nothing existing is deleted. Not applied automatically.

create table if not exists public.client_presence (
  user_id uuid primary key references auth.users(id) on delete cascade,
  last_seen timestamptz not null default now(),
  session_id uuid,
  build integer,
  platform text
);
alter table public.client_presence enable row level security;
revoke all on public.client_presence from anon, authenticated;
-- No policies: written by access_status(), read by admin_presence().

-- Upserts the caller's presence; never raises.
create or replace function private.touch_presence()
returns void language plpgsql volatile security definer set search_path = '' as $$
declare u uuid := (select auth.uid()); s uuid; v_build integer; v_platform text;
begin
  if u is null then return; end if;
  begin
    s := private.session_id();
    if s is not null then
      select c.build, c.platform into v_build, v_platform
      from public.client_sessions c where c.session_id = s and c.user_id = u;
    end if;
    insert into public.client_presence as p (user_id, last_seen, session_id, build, platform)
    values (u, now(), s, v_build, v_platform)
    on conflict (user_id) do update set
      last_seen = excluded.last_seen,
      session_id = coalesce(excluded.session_id, p.session_id),
      build = coalesce(excluded.build, p.build),
      platform = coalesce(excluded.platform, p.platform);
  exception when others then
    null; -- presence is best effort
  end;
end $$;

-- access_status (v1.3.0, unchanged answer) + presence. VOLATILE now.
create or replace function private.access_status()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer(); j public.join_requests; v_shop text; v_grace timestamptz; v_theme text;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  begin
    perform private.touch_presence();
  exception when others then
    null; -- never break access_status
  end;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is null then
    select * into j from public.join_requests x where x.user_id = (select auth.uid()) and x.approved_at is null;
    if j.user_id is not null then select s.name_ar into v_shop from public.shops s where s.id = j.shop_id; end if;
    if v_dev then select s.active_theme into v_theme from public.shops s order by s.customer_no limit 1; end if;
  else
    select s.lock_grace_until into v_grace from public.shops s where s.id = m.shop_id and s.lock_grace_until > now();
    select s.active_theme into v_theme from public.shops s where s.id = m.shop_id;
  end if;
  return jsonb_build_object(
    'developer', v_dev,
    'member', case when m.id is null then null else to_jsonb(m) end,
    'blocked', coalesce(m.blocked_by_developer, false),
    'blocked_reason', m.blocked_reason,
    'license', case when m.id is null then null else private.license_json(m.shop_id) end,
    'today', (now() at time zone 'Asia/Damascus')::date,
    'lock_grace_until', v_grace,
    'active_theme', v_theme,
    'join_request', case when j.user_id is null then null else jsonb_build_object(
      'shop_name', v_shop, 'requested_at', j.requested_at, 'rejected', j.rejected_at is not null) end,
    'rejected', m.id is null and j.user_id is null
      and exists (select 1 from public.signup_rejections r where r.user_id = (select auth.uid())));
end $$;

-- Public wrapper: re-stated VOLATILE (as before) so PostgREST keeps the
-- POST call read-write.
create or replace function public.access_status() returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.access_status(); $$;

-- Developer: who is online. Members (all shops) + pending sign-ups.
create or replace function private.admin_presence()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(x order by x.online desc, x.last_seen desc nulls last, x.email) from (
    select a.user_id, a.email, a.role, a.shop_id, a.shop_name, p.last_seen, p.build, p.platform,
      coalesce(p.last_seen > now() - interval '6 minutes', false) as online
    from (
      select coalesce(m.user_id, (select u.id from auth.users u where lower(u.email) = lower(m.email) limit 1)) as user_id,
        m.email, m.role, m.shop_id, s.name_ar as shop_name
      from public.members m join public.shops s on s.id = m.shop_id
      union all
      select u.id, u.email, 'pending', null::uuid, null::text
      from auth.users u
      where u.email is not null and u.email_confirmed_at is not null
        and not private.is_developer_email(u.email)
        and not exists (select 1 from public.members m where m.user_id = u.id or lower(m.email) = lower(u.email))
        and not exists (select 1 from public.signup_rejections r where r.user_id = u.id)
    ) a
    left join public.client_presence p on p.user_id = a.user_id
  ) x), '[]'::jsonb);
end $$;

-- ---------- grants + public wrapper (security invoker) ----------
revoke execute on function private.touch_presence(), private.admin_presence() from public, anon;
grant execute on function private.touch_presence(), private.admin_presence() to authenticated;
revoke execute on function public.access_status() from public, anon;
grant execute on function public.access_status() to authenticated;

create or replace function public.admin_presence() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_presence(); $$;

revoke execute on function public.admin_presence() from public, anon;
grant execute on function public.admin_presence() to authenticated;
