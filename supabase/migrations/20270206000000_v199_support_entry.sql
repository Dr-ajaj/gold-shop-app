-- v199 — the developer comes into a shop only when the shop says yes (2026-12-29).
--
-- The developer's ask, in his words: no new button anywhere. When he signs in
-- to a customer's shop with his developer account, the shop's owner (and any
-- signed-in manager) gets «الدعم الفني يطلب الدخول لإجراء تعديل» with «موافق» /
-- «رفض». Until the yes, the server gives the developer account nothing of the
-- shop: private.is_developer() is false and is_member() / has_role() are false
-- for it too (also when the account has a member row of its own). On the yes,
-- the shop's people see a pause screen while he works; when he signs out, closes
-- the app (no heartbeat for 5 minutes) or does nothing for 60 minutes, it ends
-- and the shop goes on by itself. A request nobody answers ends after 15 minutes.
-- Every step goes to the activity log, without the developer's e-mail.
--
-- * shops.support_consent: true = the developer needs the shop's yes (default,
--   every server this file runs on; only the Saudi base gets it). false = as
--   before v199.
-- * public.support_sessions: one row per request (pending / approved /
--   rejected / ended / expired).
-- * public.support_state(), support_request(), support_answer(id, ok),
--   support_beat(active), support_end(). The app asks support_state() every
--   few seconds; the developer's app sends support_beat() each minute.
-- * private.developer_identity(): who the account is (v161 rule), with no
--   rights. Hiding the developer (v191 / v194, is_developer_email) is unchanged.
-- * The hub's staff acts (v186 staff_call) are not part of this: they do not
--   come through a developer sign-in.
-- * server_version() = 199.
--
-- Deletes nothing. Safe to run twice. Not applied automatically. For gold-saudi
-- after v198. To switch it off: update public.shops set support_consent = false;

alter table public.shops add column if not exists support_consent boolean not null default true;
alter table public.shops alter column support_consent set default true;

create table if not exists public.support_sessions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  developer_id uuid not null,
  status text not null default 'pending' check (status in ('pending','approved','rejected','ended','expired')),
  requested_at timestamptz not null default now(),
  answered_at timestamptz,
  answered_by uuid,
  last_seen_at timestamptz,
  last_active_at timestamptz,
  ended_at timestamptz,
  end_reason text
);
create index if not exists support_sessions_live_idx on public.support_sessions (shop_id, developer_id)
  where status in ('pending', 'approved');
alter table public.support_sessions enable row level security;
revoke all on public.support_sessions from public, anon, authenticated;

-- ---------- who, and whether the shop said yes ----------
create or replace function private.developer_identity()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users u join public.developers d on d.email = lower(u.email)
    where u.id = (select auth.uid()) and u.email_confirmed_at is not null)
    and private.second_code_ok();
$$;

-- A yes that still holds: heard from within 5 minutes, used within 60.
create or replace function private.support_live(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.support_sessions s
    where s.developer_id = (select auth.uid()) and s.status = 'approved'
      and (p_shop is null or s.shop_id = p_shop)
      and s.last_seen_at > now() - interval '5 minutes'
      and s.last_active_at > now() - interval '60 minutes');
$$;

create or replace function private.support_consent_on(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.shops s where s.support_consent and (p_shop is null or s.id = p_shop));
$$;

-- The developer account, at a shop that wants its yes, without a yes.
-- (gold.support_probe: only public.access_status() below sets it, for its own
-- call, so the app can tell «the developer, waiting» from «not a member».)
create or replace function private.support_blocked(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(current_setting('gold.support_probe', true), '') <> 'on'
    and private.developer_identity() and private.support_consent_on(p_shop) and not private.support_live(p_shop);
$$;
revoke execute on function private.developer_identity(), private.support_live(uuid),
  private.support_consent_on(uuid), private.support_blocked(uuid) from public, anon;
grant execute on function private.developer_identity(), private.support_live(uuid),
  private.support_consent_on(uuid), private.support_blocked(uuid) to authenticated;

-- As in v186, and at a shop that wants its yes only with one.
create or replace function private.is_developer()
returns boolean language sql stable security definer set search_path = '' as $$
  select (private.developer_identity() and not private.support_blocked(null))
    or private.staff_acting();
$$;

-- As in v175 + not private.support_blocked(p_shop).
create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and not m.blocked_by_developer and not m.locked_by_owner and private.member_in_date(m.access_until))
    and private.license_ok(p_shop)
    and not private.support_blocked(p_shop)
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
    and not private.support_blocked(p_shop)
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

-- ---------- the log (no developer e-mail in it) ----------
create or replace function private.support_log(p_shop uuid, p_session uuid, p_step text, p_by_shop boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  values (p_shop,
    case when p_by_shop then (select auth.uid()) end,
    case when p_by_shop then (select auth.jwt() ->> 'email') end,
    'edit', 'support_access', p_session,
    jsonb_build_object('step', p_step, 'who', case when p_by_shop then null else 'الدعم الفني' end));
end $$;
revoke all on function private.support_log(uuid, uuid, text, boolean) from public, anon, authenticated;

-- Ends what ran out: a request after 15 minutes, a visit with no heartbeat for 5
-- minutes or no use for 60.
create or replace function private.support_sweep()
returns void language plpgsql security definer set search_path = '' as $$
declare r record;
begin
  for r in update public.support_sessions s set status = 'expired', ended_at = now(), end_reason = 'unanswered'
      where s.status = 'pending' and s.requested_at <= now() - interval '15 minutes'
      returning s.id, s.shop_id loop
    perform private.support_log(r.shop_id, r.id, 'expired', false);
  end loop;
  for r in update public.support_sessions s set status = 'ended', ended_at = now(),
        end_reason = case when s.last_seen_at <= now() - interval '5 minutes' then 'closed' else 'idle' end
      where s.status = 'approved'
        and (s.last_seen_at <= now() - interval '5 minutes' or s.last_active_at <= now() - interval '60 minutes')
      returning s.id, s.shop_id, s.end_reason loop
    perform private.support_log(r.shop_id, r.id, 'ended_' || r.end_reason, false);
  end loop;
end $$;
revoke all on function private.support_sweep() from public, anon, authenticated;

create or replace function private.support_shop(p_shop uuid)
returns uuid language sql stable security definer set search_path = '' as $$
  select coalesce(p_shop,
    (select m.shop_id from public.members m where m.user_id = (select auth.uid()) and m.active order by m.created_at limit 1),
    (select s.id from public.shops s order by s.customer_no limit 1));
$$;
revoke all on function private.support_shop(uuid) from public, anon, authenticated;

-- What the app shows. For the developer: his last request here. For the shop's
-- people: a request to answer (owner and manager) and whether the app pauses.
create or replace function private.support_state(p_shop uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_shop uuid := private.support_shop(p_shop); v_dev boolean := private.developer_identity();
  v_on boolean; s public.support_sessions; q public.support_sessions; v_paused boolean := false;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  perform private.support_sweep();
  v_on := private.support_consent_on(v_shop);
  if v_dev then
    select * into s from public.support_sessions x
      where x.shop_id = v_shop and x.developer_id = (select auth.uid())
      order by x.requested_at desc limit 1;
  elsif private.is_member(v_shop) then
    v_paused := exists (select 1 from public.support_sessions x where x.shop_id = v_shop and x.status = 'approved');
    if private.has_role(v_shop, array['owner', 'manager']) then
      select * into q from public.support_sessions x where x.shop_id = v_shop and x.status = 'pending'
        order by x.requested_at limit 1;
    end if;
  end if;
  return jsonb_build_object(
    'on', v_on,
    'shop_id', v_shop,
    'developer', v_dev,
    'id', s.id,
    'status', coalesce(s.status, 'none'),
    'requested_at', s.requested_at,
    'answered_at', s.answered_at,
    'expires_at', case when s.status = 'pending' then s.requested_at + interval '15 minutes' end,
    'end_reason', s.end_reason,
    'ask', case when q.id is null then null else jsonb_build_object('id', q.id, 'requested_at', q.requested_at,
      'expires_at', q.requested_at + interval '15 minutes') end,
    'paused', v_paused);
end $$;

create or replace function private.support_request(p_shop uuid)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_shop uuid := private.support_shop(p_shop); v_id uuid;
begin
  if not private.developer_identity() then raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.support_sweep();
  if private.support_consent_on(v_shop) and not exists (select 1 from public.support_sessions x
      where x.shop_id = v_shop and x.developer_id = (select auth.uid()) and x.status in ('pending', 'approved')) then
    insert into public.support_sessions (shop_id, developer_id) values (v_shop, (select auth.uid())) returning id into v_id;
    perform private.support_log(v_shop, v_id, 'requested', false);
  end if;
  return private.support_state(v_shop);
end $$;

create or replace function private.support_answer(p_id uuid, p_ok boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare s public.support_sessions;
begin
  perform private.support_sweep();
  select * into s from public.support_sessions x where x.id = p_id;
  if s.id is null or private.developer_identity() or not private.has_role(s.shop_id, array['owner', 'manager']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if s.status <> 'pending' then raise exception 'already answered' using errcode = 'GS409'; end if;
  update public.support_sessions set status = case when p_ok then 'approved' else 'rejected' end,
      answered_at = now(), answered_by = (select auth.uid()),
      last_seen_at = case when p_ok then now() end, last_active_at = case when p_ok then now() end,
      ended_at = case when p_ok then null else now() end
    where id = p_id;
  perform private.support_log(s.shop_id, s.id, case when p_ok then 'approved' else 'rejected' end, true);
  return private.support_state(s.shop_id);
end $$;

-- The developer's app, each minute while open: [p_active] = he used it since.
create or replace function private.support_beat(p_active boolean)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
begin
  if not private.developer_identity() then raise exception 'not allowed' using errcode = '42501'; end if;
  perform private.support_sweep();
  update public.support_sessions set last_seen_at = now(),
      last_active_at = case when p_active then now() else last_active_at end
    where developer_id = (select auth.uid()) and status = 'approved';
  return private.support_state(null);
end $$;

-- Sign-out (or «إلغاء الطلب»): ends his request or visit. Anyone else: nothing.
create or replace function private.support_end()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare r record;
begin
  if not private.developer_identity() then return null; end if;
  for r in update public.support_sessions s set status = 'ended', ended_at = now(),
        end_reason = case when s.status = 'pending' then 'cancelled' else 'signed_out' end
      where s.developer_id = (select auth.uid()) and s.status in ('pending', 'approved')
      returning s.id, s.shop_id, s.end_reason loop
    perform private.support_log(r.shop_id, r.id, 'ended_' || r.end_reason, false);
  end loop;
  return private.support_state(null);
end $$;

revoke all on function private.support_state(uuid), private.support_request(uuid), private.support_answer(uuid, boolean),
  private.support_beat(boolean), private.support_end() from public, anon;
grant execute on function private.support_state(uuid), private.support_request(uuid), private.support_answer(uuid, boolean),
  private.support_beat(boolean), private.support_end() to authenticated;

-- ---------- what the app calls ----------
-- access_status (v157) says who the account is also while it waits: the
-- developer flag, his theme and the licence, no rows of the shop.
create or replace function public.access_status() returns jsonb
language plpgsql volatile security invoker set search_path = '' as $$
declare v_wait boolean := private.support_blocked(null); j jsonb;
begin
  if v_wait then perform set_config('gold.support_probe', 'on', true); end if;
  j := private.access_status();
  perform set_config('gold.support_probe', '', true);
  return j || jsonb_build_object('support_waiting', v_wait);
end $$;
revoke execute on function public.access_status() from public, anon;
grant execute on function public.access_status() to authenticated;

create or replace function public.support_state(p_shop uuid default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.support_state(p_shop); $$;
create or replace function public.support_request(p_shop uuid default null) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.support_request(p_shop); $$;
create or replace function public.support_answer(p_id uuid, p_ok boolean) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.support_answer(p_id, p_ok); $$;
create or replace function public.support_beat(p_active boolean default false) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.support_beat(p_active); $$;
create or replace function public.support_end() returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.support_end(); $$;
revoke all on function public.support_state(uuid), public.support_request(uuid), public.support_answer(uuid, boolean),
  public.support_beat(boolean), public.support_end() from public, anon;
grant execute on function public.support_state(uuid), public.support_request(uuid), public.support_answer(uuid, boolean),
  public.support_beat(boolean), public.support_end() to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 199 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
