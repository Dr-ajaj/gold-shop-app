-- v201 — «الدعم الفني» as a session (2026-12-29).
--
-- The developer's ask: the shop's user does not write into an open thread any
-- more. «الدعم» first shows «تواصل مع الدعم الفني» and a button «اطلب محادثة»
-- (a short subject, optional). The request waits in «قاعدة البيانات»; the
-- developer taps «قبول» and the chat opens on both sides by itself. When he
-- presses «إنهاء المحادثة», the user sees «انتهت الجلسة، شكراً لك» and the
-- conversation is deleted (messages, pictures, recordings); only one line
-- stays: when, which shop, how long. A request nobody accepts within 30
-- minutes ends as «الدعم غير متاح الآن»; the user can ask again.
--
-- * Messages stay where they are (public.support_messages, v142 / v178 / v182)
--   and go through the same functions; with the switch on, a message needs a
--   live session of that conversation (the owner's, or an employee's own).
-- * public.support_chat_sessions: one row per request. After the end the row
--   is the log line (no subject, no words).
-- * Shop app: support_chat_state(shop), support_chat_request(shop, subject),
--   support_chat_cancel(shop), support_chat_seen(shop).
-- * Hub: admin_support_chat_sessions(), admin_support_chat_accept(id),
--   admin_support_chat_end(id), admin_support_chat_open(shop, member) (the
--   developer starts a session himself).
-- * shops.support_chat_sessions: true = sessions (default). false = the open
--   thread as before v201.
-- * A new request and an accepted one ring the hub / the user's phones (as
--   v182 support_push). Hub employees: the list, accept and end are on the
--   staff_call list.
-- * Not the same as v199 public.support_sessions (the developer entering a
--   shop); nothing of v199 changes.
-- * server_version() = 201.
--
-- Deletes nothing on install. Safe to run twice. Not applied automatically.
-- For gold-saudi after v200. To switch it off: update public.shops set support_chat_sessions = false;

alter table public.shops add column if not exists support_chat_sessions boolean not null default true;

create table if not exists public.support_chat_sessions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  member_id uuid references public.members(id) on delete cascade, -- null = the owner's conversation
  subject text check (length(subject) <= 120),
  status text not null default 'pending' check (status in ('pending', 'active', 'ended', 'expired', 'cancelled')),
  requested_at timestamptz not null default now(),
  accepted_at timestamptz,
  ended_at timestamptz,
  seconds int check (seconds >= 0),         -- accept → end
  by_developer boolean not null default false, -- the developer opened it himself
  seen boolean not null default false        -- the user has seen how it ended
);
create unique index if not exists support_chat_sessions_live_idx
  on public.support_chat_sessions (shop_id, coalesce(member_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where status in ('pending', 'active');
create index if not exists support_chat_sessions_shop_idx on public.support_chat_sessions (shop_id, requested_at desc);
alter table public.support_chat_sessions enable row level security;
revoke all on public.support_chat_sessions from public, anon, authenticated;

-- ---------------------------------------------------------------- helpers

create or replace function private.support_chat_on(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select s.support_chat_sessions from public.shops s where s.id = p_shop), false);
$$;

-- A request nobody accepted within 30 minutes.
create or replace function private.support_chat_expire()
returns void language sql security definer set search_path = '' as $$
  update public.support_chat_sessions
     set status = 'expired', ended_at = requested_at + interval '30 minutes', subject = null
   where status = 'pending' and requested_at < now() - interval '30 minutes';
$$;

create or replace function private.support_chat_live(p_shop uuid, p_member uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.support_chat_sessions s
    where s.shop_id = p_shop and s.member_id is not distinct from p_member and s.status = 'active');
$$;

create or replace function private.support_chat_json(s public.support_chat_sessions)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', s.id, 'status', s.status, 'subject', s.subject,
    'requested_at', s.requested_at, 'accepted_at', s.accepted_at, 'ended_at', s.ended_at,
    'seconds', s.seconds, 'wait_minutes', 30);
$$;

-- ---------------------------------------------------------------- the shop's side

-- The caller's own session: the live one, else the last one whose end the
-- user has not seen yet; {status: none} otherwise. {on: false} = no sessions here.
create or replace function private.support_chat_state(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop); s public.support_chat_sessions;
begin
  if not private.support_chat_on(p_shop) then return jsonb_build_object('on', false, 'status', 'none'); end if;
  perform private.support_chat_expire();
  select * into s from public.support_chat_sessions x
   where x.shop_id = p_shop and x.member_id is not distinct from v
     and (x.status in ('pending', 'active') or not x.seen)
   order by x.requested_at desc limit 1;
  if s.id is null then return jsonb_build_object('on', true, 'status', 'none'); end if;
  return private.support_chat_json(s) || jsonb_build_object('on', true);
end $$;

create or replace function private.support_chat_request(p_shop uuid, p_subject text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop); s public.support_chat_sessions;
  v_subject text := nullif(left(trim(coalesce(p_subject, '')), 120), '');
begin
  if not private.support_chat_on(p_shop) then raise exception 'sessions off' using errcode = '42501'; end if;
  perform private.support_chat_expire();
  select * into s from public.support_chat_sessions x
   where x.shop_id = p_shop and x.member_id is not distinct from v and x.status in ('pending', 'active');
  if s.id is not null then return private.support_chat_json(s) || jsonb_build_object('on', true); end if;
  if (select count(*) from public.support_chat_sessions x where x.shop_id = p_shop and x.member_id is not distinct from v
        and not x.by_developer and x.requested_at > now() - interval '1 hour') >= 6 then
    raise exception 'too many requests' using errcode = '54000';
  end if;
  update public.support_chat_sessions set seen = true
   where shop_id = p_shop and member_id is not distinct from v and not seen;
  insert into public.support_chat_sessions (shop_id, member_id, subject)
  values (p_shop, v, v_subject) returning * into s;
  return private.support_chat_json(s) || jsonb_build_object('on', true);
end $$;

-- The user changes his mind while waiting.
create or replace function private.support_chat_cancel(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  update public.support_chat_sessions set status = 'cancelled', ended_at = now(), subject = null, seen = true
   where shop_id = p_shop and member_id is not distinct from v and status = 'pending';
  return private.support_chat_state(p_shop);
end $$;

-- «تم» on «انتهت الجلسة» / «الدعم غير متاح»: back to the first screen.
create or replace function private.support_chat_seen(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  update public.support_chat_sessions set seen = true
   where shop_id = p_shop and member_id is not distinct from v and status not in ('pending', 'active') and not seen;
  return private.support_chat_state(p_shop);
end $$;

-- As in v182, and with sessions on: only inside the conversation's live session
-- (then also an employee's first message, without the developer writing first).
create or replace function private.support_write(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int, p_wave text, p_reply uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  if private.support_chat_on(p_shop) then
    if not private.support_chat_live(p_shop, v) then
      raise exception 'no session' using errcode = '42501', hint = 'support_session';
    end if;
  -- Staff answer; the developer starts.
  elsif v is not null and not exists (select 1 from public.support_messages x where x.shop_id = p_shop and x.member_id = v) then
    raise exception 'no conversation' using errcode = '42501';
  end if;
  if (select count(*) from public.support_messages x where x.shop_id = p_shop and x.member_id is not distinct from v
        and not x.from_developer and x.created_at > now() - interval '1 hour') >= 60 then
    raise exception 'too many messages' using errcode = '54000';
  end if;
  return private.support_put(p_shop, v, p_body, p_kind, p_data, p_seconds, p_wave, p_reply, false);
end $$;

-- ---------------------------------------------------------------- the hub's side

create or replace function private.admin_support_chat_sessions()
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  perform private.support_chat_expire();
  return coalesce((select jsonb_agg(private.support_chat_json(c) || jsonb_build_object(
      'shop_id', c.shop_id, 'shop_name', s.name_ar, 'member_id', c.member_id,
      'member_name', split_part(m.email, '@', 1), 'member_role', coalesce(m.role, 'owner'))
      order by c.requested_at)
    from public.support_chat_sessions c join public.shops s on s.id = c.shop_id
    left join public.members m on m.id = c.member_id
    where c.status in ('pending', 'active')), '[]'::jsonb);
end $$;

create or replace function private.admin_support_chat_accept(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.support_chat_sessions;
begin
  perform private.require_developer();
  perform private.support_chat_expire();
  update public.support_chat_sessions set status = 'active', accepted_at = now()
   where id = p_id and status = 'pending' returning * into s;
  if s.id is null then
    select * into s from public.support_chat_sessions where id = p_id;
    if s.status = 'active' then return private.support_chat_json(s); end if;
    raise exception 'request gone' using errcode = '22023', hint = 'support_session_gone';
  end if;
  return private.support_chat_json(s);
end $$;

-- Ends the session and deletes its conversation; a request still waiting ends
-- as «not available». Returns the log line.
create or replace function private.admin_support_chat_end(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.support_chat_sessions; k int := 0;
begin
  perform private.require_developer();
  update public.support_chat_sessions
     set status = case when status = 'active' then 'ended' else 'expired' end, ended_at = now(), subject = null,
         seconds = case when status = 'active' then greatest(0, extract(epoch from now() - accepted_at)::int) end
   where id = p_id and status in ('pending', 'active') returning * into s;
  if s.id is null then raise exception 'no live session' using errcode = '22023', hint = 'support_session_gone'; end if;
  if s.status = 'ended' then
    delete from public.support_messages where shop_id = s.shop_id and member_id is not distinct from s.member_id;
    get diagnostics k = row_count;
  end if;
  return private.support_chat_json(s) || jsonb_build_object('deleted', k,
    'shop_name', (select name_ar from public.shops where id = s.shop_id));
end $$;

-- The developer starts a session himself (a waiting request is accepted).
create or replace function private.admin_support_chat_open(p_shop uuid, p_member uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare s public.support_chat_sessions;
begin
  perform private.require_developer();
  perform private.support_chat_expire();
  if p_member is not null and not (private.feature_open(p_shop, 'support_staff') and exists (select 1 from public.members m
      where m.id = p_member and m.shop_id = p_shop and m.role <> 'owner' and m.active and m.user_id is not null)) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  update public.support_chat_sessions set status = 'active', accepted_at = now()
   where shop_id = p_shop and member_id is not distinct from p_member and status = 'pending' returning * into s;
  if s.id is null then
    select * into s from public.support_chat_sessions
     where shop_id = p_shop and member_id is not distinct from p_member and status = 'active';
  end if;
  if s.id is null then
    update public.support_chat_sessions set seen = true
     where shop_id = p_shop and member_id is not distinct from p_member and not seen;
    insert into public.support_chat_sessions (shop_id, member_id, status, accepted_at, by_developer)
    values (p_shop, p_member, 'active', now(), true) returning * into s;
  end if;
  return private.support_chat_json(s);
end $$;

-- As in v182, and with sessions on: only inside a live session.
create or replace function private.admin_support_write(p_shop uuid, p_member uuid, p_body text, p_kind text, p_data text,
  p_seconds int, p_wave text, p_reply uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_member is not null and not (private.feature_open(p_shop, 'support_staff') and exists (select 1 from public.members m
      where m.id = p_member and m.shop_id = p_shop and m.role <> 'owner' and m.active and m.user_id is not null)) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if private.support_chat_on(p_shop) and not private.support_chat_live(p_shop, p_member) then
    raise exception 'no session' using errcode = '42501', hint = 'support_session';
  end if;
  perform private.admin_support_read(p_shop, p_member);
  return private.support_put(p_shop, p_member, p_body, p_kind, p_data, p_seconds, p_wave, p_reply, true);
end $$;

-- ---------------------------------------------------------------- rings (as v182 support_push)

create or replace function private.support_chat_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb := '[]'::jsonb; dev boolean;
begin
  if tg_op = 'INSERT' and new.status = 'pending' then dev := true;
  elsif tg_op = 'UPDATE' and new.status = 'active' and old.status = 'pending' then dev := false;
  else return new; end if;
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  if not dev then
    select coalesce(jsonb_agg(t.token), '[]'::jsonb) into toks from public.push_tokens t
     where t.shop_id = new.shop_id and exists (select 1 from public.members m
       where m.shop_id = new.shop_id and m.user_id = t.user_id and m.active and not m.blocked_by_developer
         and case when new.member_id is null then m.role = 'owner' else m.id = new.member_id end);
  end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'support',
      'to', case when dev then 'developer' else 'shop' end,
      'text', case when dev then left('طلب محادثة دعم' || coalesce(': ' || new.subject, ''), 180)
                   else 'الدعم الفني جاهز، افتح المحادثة' end,
      'tokens', toks),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop the request
end $$;
drop trigger if exists support_chat_push on public.support_chat_sessions;
create trigger support_chat_push after insert or update of status on public.support_chat_sessions
  for each row execute function private.support_chat_push();

-- ---------------------------------------------------------------- hub employees (v186)

insert into private.staff_acts (fn, keys, writes) values
  ('admin_support_chat_sessions', '{chat.read}', false),
  ('admin_support_chat_accept',   '{chat.reply,chat.staff}', true),
  ('admin_support_chat_open',     '{chat.reply,chat.staff}', true),
  ('admin_support_chat_end',      '{chat.close}', true)
on conflict (fn) do update set keys = excluded.keys, writes = excluded.writes;

-- As in v186, and an employee without chat.staff sees the owners' sessions only.
create or replace function private.staff_trim(p_do text, a jsonb, p_keys text[], r jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_do = 'admin_shops' then
    if not p_keys && array['shop.status', 'license.extend', 'shop.message', 'shop.theme', 'care.backup'] then
      return (select coalesce(jsonb_agg(jsonb_build_object('shop_id', x -> 'shop_id', 'name_ar', x -> 'name_ar', 'customer_no', x -> 'customer_no')), '[]') from jsonb_array_elements(r) x);
    end if;
    return (select coalesce(jsonb_agg(x - 'note'), '[]') from jsonb_array_elements(r) x); -- the note is the admin's alone
  elsif p_do in ('admin_support_all', 'admin_support_people', 'admin_support_chat_sessions') and not 'chat.staff' = any (p_keys) then
    return (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(r) x where x ->> 'member_id' is null);
  elsif p_do = 'admin_activity' then
    -- Who did what and when, never the shop's numbers and customers.
    return (select coalesce(jsonb_agg(x - 'details'), '[]') from jsonb_array_elements(r) x);
  end if;
  -- Changes of the licence answer with the shop's row: without that note too.
  if jsonb_typeof(r) = 'object' then return r - 'note'; end if;
  return r;
end $$;

-- ---------------------------------------------------------------- the doors

create or replace function public.support_chat_state(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_chat_state(p_shop); $$;
create or replace function public.support_chat_request(p_shop uuid, p_subject text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_chat_request(p_shop, p_subject); $$;
create or replace function public.support_chat_cancel(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_chat_cancel(p_shop); $$;
create or replace function public.support_chat_seen(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_chat_seen(p_shop); $$;
create or replace function public.admin_support_chat_sessions() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_chat_sessions(); $$;
create or replace function public.admin_support_chat_accept(p_id uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_chat_accept(p_id); $$;
create or replace function public.admin_support_chat_end(p_id uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_chat_end(p_id); $$;
create or replace function public.admin_support_chat_open(p_shop uuid, p_member uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_chat_open(p_shop, p_member); $$;

do $$
declare f text;
begin
  foreach f in array array['support_chat_expire()', 'support_chat_json(public.support_chat_sessions)', 'support_chat_push()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['support_chat_on(uuid)', 'support_chat_live(uuid, uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
  end loop;
  foreach f in array array['support_chat_state(uuid)', 'support_chat_request(uuid, text)', 'support_chat_cancel(uuid)',
    'support_chat_seen(uuid)', 'admin_support_chat_sessions()', 'admin_support_chat_accept(uuid)',
    'admin_support_chat_end(uuid)', 'admin_support_chat_open(uuid, uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 201 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
