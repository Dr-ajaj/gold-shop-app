-- v182 chats like WhatsApp: a reply points at the message it answers, a
-- recording keeps the shape of its sound, and the developer can write to any
-- member of a shop («الدعم الفني»), not only its owner. Needs v178, v179, v180.
-- The developer still has no way to read what the owner and the staff write to
-- each other. Older apps and hubs keep working with the owner's conversation.
-- Safe to run twice. Not applied automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('support_staff', 'مراسلة الدعم مع الموظفين', true, true, false, 113),
  -- Closed: it works only once the shop has its own translation account.
  ('chat_translate', 'ترجمة المحادثات', true, false, false, 114)
on conflict (key) do nothing;

-- member_id: whose conversation with the developer; null = the owner's.
-- media_wave: one hex digit per bar of the recording.
alter table public.support_messages
  add column if not exists member_id uuid references public.members(id) on delete cascade,
  add column if not exists reply_to uuid references public.support_messages(id) on delete set null,
  add column if not exists media_wave text check (media_wave ~ '^[0-9a-f]{1,64}$');
create index if not exists support_messages_member_idx on public.support_messages (shop_id, member_id, created_at desc);
create index if not exists support_messages_reply_idx on public.support_messages (reply_to) where reply_to is not null;
alter table public.chat_messages
  add column if not exists reply_to uuid references public.chat_messages(id) on delete set null,
  add column if not exists media_wave text check (media_wave ~ '^[0-9a-f]{1,64}$');
create index if not exists chat_messages_reply_idx on public.chat_messages (reply_to) where reply_to is not null;

-- ---------------------------------------------------------------- support

-- Which conversation is the caller's own: null = the owner's.
create or replace function private.support_mine(p_shop uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v uuid;
begin
  if not private.is_member(p_shop) then raise exception 'members only' using errcode = '42501'; end if;
  if private.has_role(p_shop, array['owner']) then return null; end if;
  if private.feature_open(p_shop, 'support_staff') then
    select m.id into v from public.members m where m.shop_id = p_shop and m.user_id = (select auth.uid());
  end if;
  if v is null then raise exception 'owner only' using errcode = '42501'; end if;
  return v;
end $$;

drop function if exists private.support_put(uuid, text, text, text, int, boolean);
create or replace function private.support_put(p_shop uuid, p_member uuid, p_body text, p_kind text, p_data text,
  p_seconds int, p_wave text, p_reply uuid, p_dev boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.support_messages; v_body text := trim(coalesce(p_body, ''));
begin
  if (p_kind is null and v_body = '') or length(v_body) > 2000 then
    raise exception 'bad message' using errcode = '22023';
  end if;
  if p_kind is not null and (p_kind not in ('image', 'voice') or coalesce(p_data, '') = '') then
    raise exception 'bad media' using errcode = '22023';
  end if;
  if p_reply is not null and not exists (select 1 from public.support_messages x
      where x.id = p_reply and x.shop_id = p_shop and x.member_id is not distinct from p_member) then
    raise exception 'bad reply' using errcode = '22023';
  end if;
  insert into public.support_messages (shop_id, member_id, user_id, email, body, from_developer, media_kind, media_seconds, media_wave, reply_to)
  values (p_shop, p_member, (select auth.uid()), (select auth.jwt() ->> 'email'),
          -- The text of a message with no words (also what the notification says).
          coalesce(nullif(v_body, ''), case p_kind when 'voice' then 'رسالة صوتية' else 'صورة' end),
          p_dev, p_kind, greatest(coalesce(p_seconds, 0), 0),
          case when p_kind = 'voice' then nullif(p_wave, '') end, p_reply)
  returning * into r;
  if p_kind is not null then insert into public.support_media (message_id, data) values (r.id, p_data); end if;
  return to_jsonb(r) - 'user_id';
end $$;

create or replace function private.support_write(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int, p_wave text, p_reply uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  -- Staff answer; the developer starts.
  if v is not null and not exists (select 1 from public.support_messages x where x.shop_id = p_shop and x.member_id = v) then
    raise exception 'no conversation' using errcode = '42501';
  end if;
  if (select count(*) from public.support_messages x where x.shop_id = p_shop and x.member_id is not distinct from v
        and not x.from_developer and x.created_at > now() - interval '1 hour') >= 60 then
    raise exception 'too many messages' using errcode = '54000';
  end if;
  return private.support_put(p_shop, v, p_body, p_kind, p_data, p_seconds, p_wave, p_reply, false);
end $$;

-- What older apps call: the owner only, as before.
create or replace function private.support_send(p_shop uuid, p_body text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_role(p_shop, array['owner']) then raise exception 'owner only' using errcode = '42501'; end if;
  return private.support_write(p_shop, p_body, null, null, 0, null, null);
end $$;
create or replace function private.support_send_media(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_role(p_shop, array['owner']) then raise exception 'owner only' using errcode = '42501'; end if;
  return private.support_write(p_shop, p_body, coalesce(p_kind, ''), p_data, p_seconds, null, null);
end $$;

create or replace function private.support_thread(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  update public.support_messages set read_at = now()
   where shop_id = p_shop and member_id is not distinct from v and from_developer and read_at is null;
  return coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' order by x.created_at) from (
    select * from public.support_messages m where m.shop_id = p_shop and m.member_id is not distinct from v
    order by m.created_at desc limit 200) x), '[]'::jsonb);
end $$;

-- For the list and the dot, without marking anything read; null = nothing open.
create or replace function private.support_peek(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  return (select jsonb_build_object('body', m.body, 'kind', m.media_kind, 'at', m.created_at, 'mine', not m.from_developer,
      'unread', (select count(*) from public.support_messages u where u.shop_id = p_shop
        and u.member_id is not distinct from v and u.from_developer and u.read_at is null))
    from public.support_messages m where m.shop_id = p_shop and m.member_id is not distinct from v
    order by m.created_at desc limit 1);
end $$;

create or replace function private.support_media(p_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare m public.support_messages;
begin
  if not private.is_developer() then
    select * into m from public.support_messages where id = p_id;
    if m.id is null or private.support_mine(m.shop_id) is distinct from m.member_id then
      raise exception 'not allowed' using errcode = '42501';
    end if;
  end if;
  return (select data from public.support_media where message_id = p_id);
end $$;

-- ---------------------------------------------------------------- the hub

create or replace function private.admin_support_people()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((
    select jsonb_agg(jsonb_build_object('shop_id', s.id, 'shop_name', s.name_ar, 'member_id', p.id, 'name', p.name, 'role', p.role)
      order by s.customer_no, p.ord, p.name)
    from public.shops s cross join lateral (
      select null::uuid as id, null::text as name, 'owner' as role, 0 as ord
      union all
      select m.id, split_part(m.email, '@', 1), m.role, case m.role when 'manager' then 1 else 2 end
      from public.members m
      where m.shop_id = s.id and m.role <> 'owner' and m.active and m.user_id is not null
        and private.feature_open(s.id, 'support_staff')) p), '[]'::jsonb);
end $$;

-- The last messages of every conversation, words only.
create or replace function private.admin_support_all()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' - 'n' order by x.created_at) from (
    select m.*, s.name_ar as shop_name, split_part(p.email, '@', 1) as member_name, p.role as member_role,
      row_number() over (partition by m.shop_id, m.member_id order by m.created_at desc) as n
    from public.support_messages m join public.shops s on s.id = m.shop_id
    left join public.members p on p.id = m.member_id) x where x.n <= 100), '[]'::jsonb);
end $$;

create or replace function private.admin_support_write(p_shop uuid, p_member uuid, p_body text, p_kind text, p_data text,
  p_seconds int, p_wave text, p_reply uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_member is not null and not (private.feature_open(p_shop, 'support_staff') and exists (select 1 from public.members m
      where m.id = p_member and m.shop_id = p_shop and m.role <> 'owner' and m.active and m.user_id is not null)) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  perform private.admin_support_read(p_shop, p_member);
  return private.support_put(p_shop, p_member, p_body, p_kind, p_data, p_seconds, p_wave, p_reply, true);
end $$;

create or replace function private.admin_support_read(p_shop uuid, p_member uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.support_messages set read_at = now()
   where shop_id = p_shop and member_id is not distinct from p_member and not from_developer and read_at is null;
end $$;

create or replace function private.admin_support_close_one(p_shop uuid, p_member uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare k int;
begin
  perform private.require_developer();
  delete from public.support_messages where shop_id = p_shop and member_id is not distinct from p_member;
  get diagnostics k = row_count;
  return k;
end $$;

-- What older hubs call: the owner's conversation, as before.
create or replace function private.admin_support_inbox()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(to_jsonb(x) - 'user_id' order by x.created_at) from (
    select m.*, s.name_ar as shop_name from public.support_messages m join public.shops s on s.id = m.shop_id
    where m.member_id is null order by m.created_at desc limit 300) x), '[]'::jsonb);
end $$;
create or replace function private.admin_support_reply(p_shop uuid, p_body text)
returns jsonb language sql security definer set search_path = '' as $$
  select private.admin_support_write(p_shop, null, p_body, null, null, 0, null, null);
$$;
create or replace function private.admin_support_send_media(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int)
returns jsonb language sql security definer set search_path = '' as $$
  select private.admin_support_write(p_shop, null, p_body, coalesce(p_kind, ''), p_data, p_seconds, null, null);
$$;
create or replace function private.admin_support_close(p_shop uuid)
returns int language sql security definer set search_path = '' as $$ select private.admin_support_close_one(p_shop, null); $$;

-- As in v143, but a member's conversation rings that member's phones only.
create or replace function private.support_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb := '[]'::jsonb;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  if new.from_developer then
    select coalesce(jsonb_agg(t.token), '[]'::jsonb) into toks from public.push_tokens t
     where t.shop_id = new.shop_id and exists (select 1 from public.members m
       where m.shop_id = new.shop_id and m.user_id = t.user_id and m.active and not m.blocked_by_developer
         and case when new.member_id is null then m.role = 'owner' else m.id = new.member_id end);
  end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'support',
      'to', case when new.from_developer then 'shop' else 'developer' end,
      'text', left(new.body, 180), 'tokens', toks),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop the message
end $$;

-- ---------------------------------------------------------------- «المراسلة»

create or replace function private.chat_write(p_shop uuid, p_to uuid, p_body text, p_kind text, p_data text, p_seconds int, p_wave text, p_reply uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare me uuid := private.chat_me(p_shop); v uuid; v_body text := trim(coalesce(p_body, ''));
begin
  if not private.chat_allowed(me, p_to) then raise exception 'not allowed' using errcode = '42501'; end if;
  if (p_kind is null and v_body = '') or length(v_body) > 2000
     or (p_kind is not null and (p_kind not in ('image', 'voice') or coalesce(p_data, '') = '')) then
    raise exception 'bad message' using errcode = '22023';
  end if;
  if (select count(*) from public.chat_messages x where x.from_member = me and x.created_at > now() - interval '1 minute') >= 30 then
    raise exception 'too many messages' using errcode = '54000';
  end if;
  perform private.chat_purge();
  -- What it answers may have just been purged: then it is a plain message.
  if p_reply is not null and exists (select 1 from public.chat_messages x where x.id = p_reply) and not exists (
      select 1 from public.chat_messages x where x.id = p_reply
        and ((x.from_member = me and x.to_member = p_to) or (x.from_member = p_to and x.to_member = me))) then
    raise exception 'bad reply' using errcode = '22023';
  end if;
  insert into public.chat_messages (shop_id, from_member, to_member, body, media_kind, media_seconds, media_wave, reply_to)
  values (p_shop, me, p_to, v_body, p_kind, greatest(coalesce(p_seconds, 0), 0),
    case when p_kind = 'voice' then nullif(p_wave, '') end, (select x.id from public.chat_messages x where x.id = p_reply))
  returning id into v;
  if p_kind is not null then insert into public.chat_media (message_id, data) values (v, p_data); end if;
  delete from public.chat_typing where from_member = me and to_member = p_to;
  return v;
end $$;

create or replace function private.chat_send(p_shop uuid, p_to uuid, p_body text, p_kind text, p_data text, p_seconds int)
returns uuid language sql security definer set search_path = '' as $$
  select private.chat_write(p_shop, p_to, p_body, p_kind, p_data, p_seconds, null, null);
$$;

create or replace function private.chat_state(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare me uuid := private.chat_me(p_shop);
begin
  perform private.chat_purge();
  return jsonb_build_object('now', now(), 'people', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'name', split_part(p.email, '@', 1), 'role', p.role,
      'typing', exists (select 1 from public.chat_typing t
        where t.from_member = p.id and t.to_member = me and t.at > now() - interval '8 seconds'),
      'messages', coalesce((select jsonb_agg(jsonb_build_object(
          'id', x.id, 'mine', x.from_member = me, 'body', x.body, 'kind', x.media_kind,
          'seconds', x.media_seconds, 'wave', x.media_wave, 'reply', x.reply_to,
          'at', x.created_at, 'read', x.read_at is not null) order by x.created_at, x.id)
        from public.chat_messages x
        where (x.from_member = me and x.to_member = p.id) or (x.from_member = p.id and x.to_member = me)), '[]'::jsonb)
      ) order by p.created_at, p.id)
    from public.members p where p.shop_id = p_shop and private.chat_allowed(me, p.id)), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- translation

-- Asked by the 'translate' function with the caller's own sign-in.
create or replace function private.translate_open(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select (private.is_developer() or private.is_member(p_shop)) and private.feature_open(p_shop, 'chat_translate');
$$;

-- ---------------------------------------------------------------- what the apps call

create or replace function public.support_write(p_shop uuid, p_body text, p_kind text default null, p_data text default null, p_seconds int default 0, p_wave text default null, p_reply uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_write(p_shop, p_body, p_kind, p_data, p_seconds, p_wave, p_reply); $$;
create or replace function public.support_peek(p_shop uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.support_peek(p_shop); $$;
create or replace function public.admin_support_people() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_support_people(); $$;
create or replace function public.admin_support_all() returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.admin_support_all(); $$;
create or replace function public.admin_support_write(p_shop uuid, p_member uuid, p_body text, p_kind text default null, p_data text default null, p_seconds int default 0, p_wave text default null, p_reply uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_write(p_shop, p_member, p_body, p_kind, p_data, p_seconds, p_wave, p_reply); $$;
create or replace function public.admin_support_read(p_shop uuid, p_member uuid) returns void
language sql security invoker set search_path = '' as $$ select private.admin_support_read(p_shop, p_member); $$;
create or replace function public.admin_support_close_one(p_shop uuid, p_member uuid) returns int
language sql security invoker set search_path = '' as $$ select private.admin_support_close_one(p_shop, p_member); $$;
create or replace function public.chat_write(p_shop uuid, p_to uuid, p_body text, p_kind text default null, p_data text default null, p_seconds int default 0, p_wave text default null, p_reply uuid default null) returns uuid
language sql security invoker set search_path = '' as $$ select private.chat_write(p_shop, p_to, p_body, p_kind, p_data, p_seconds, p_wave, p_reply); $$;
create or replace function public.translate_open(p_shop uuid) returns boolean
language sql stable security invoker set search_path = '' as $$ select private.translate_open(p_shop); $$;

do $$
declare f text;
begin
  foreach f in array array['support_mine(uuid)', 'support_put(uuid, uuid, text, text, text, int, text, uuid, boolean)', 'support_push()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['support_write(uuid, text, text, text, int, text, uuid)', 'support_peek(uuid)', 'admin_support_people()',
    'admin_support_all()', 'admin_support_write(uuid, uuid, text, text, text, int, text, uuid)', 'admin_support_read(uuid, uuid)',
    'admin_support_close_one(uuid, uuid)', 'chat_write(uuid, uuid, text, text, text, int, text, uuid)', 'translate_open(uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 182 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
