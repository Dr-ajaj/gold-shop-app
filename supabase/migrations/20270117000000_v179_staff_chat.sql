-- v179 «المراسلة»: the owner and managers with their staff. Staff never message
-- each other, nor do managers. A conversation goes whole, pictures and
-- recordings included, 24 hours after its last message. Switch 'staff_chat':
-- closed until opened from the hub. Needs v143 (push) and v162.
-- Safe to run twice. Not applied automatically.

insert into public.features (key, title_ar, released, full_plan, sort) values
  ('staff_chat', 'المراسلة', true, false, 110)
on conflict (key) do nothing;

create table if not exists public.chat_messages (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  from_member uuid not null references public.members(id) on delete cascade,
  to_member uuid not null references public.members(id) on delete cascade,
  body text not null default '' check (length(body) <= 2000),
  media_kind text check (media_kind in ('image', 'voice')),
  media_seconds int not null default 0,
  created_at timestamptz not null default now(),
  read_at timestamptz,
  check (from_member <> to_member)
);
create index if not exists chat_messages_shop_idx on public.chat_messages (shop_id, created_at);

-- The bytes (base64) stay apart so listing stays light (as in v178).
create table if not exists public.chat_media (
  message_id uuid primary key references public.chat_messages(id) on delete cascade,
  data text not null check (length(data) between 1 and 40000000)
);

-- «يكتب الآن».
create table if not exists public.chat_typing (
  from_member uuid not null references public.members(id) on delete cascade,
  to_member uuid not null references public.members(id) on delete cascade,
  at timestamptz not null default now(),
  primary key (from_member, to_member)
);

alter table public.chat_messages enable row level security;
alter table public.chat_media enable row level security;
alter table public.chat_typing enable row level security;
revoke all on public.chat_messages, public.chat_media, public.chat_typing from anon, authenticated;
-- No policies: only through the functions below.

-- The caller's own member row; raises when the chat is not theirs to use.
create or replace function private.chat_me(p_shop uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v uuid;
begin
  if not private.is_member(p_shop) or not private.feature_open(p_shop, 'staff_chat') then
    raise exception 'chat closed' using errcode = '42501';
  end if;
  select m.id into v from public.members m where m.shop_id = p_shop and m.user_id = (select auth.uid());
  if v is null then raise exception 'members only' using errcode = '42501'; end if;
  return v;
end $$;

-- Same rule as canChat() in the app: the owner with everyone, a manager with
-- the staff. Someone blocked, locked or not signed up yet is left out.
create or replace function private.chat_allowed(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select a.shop_id = b.shop_id and a.id <> b.id
      and b.active and b.user_id is not null and not b.blocked_by_developer and not b.locked_by_owner
      and private.member_in_date(b.access_until)
      and case when a.role = 'owner' or b.role = 'owner' then a.role <> b.role
               else (a.role = 'manager') <> (b.role = 'manager') end
    from public.members a, public.members b where a.id = p_a and b.id = p_b), false);
$$;

create or replace function private.chat_purge()
returns void language sql security definer set search_path = '' as $$
  delete from public.chat_messages m where not exists (
    select 1 from public.chat_messages n
    where n.shop_id = m.shop_id and n.created_at > now() - interval '24 hours'
      and least(n.from_member, n.to_member) = least(m.from_member, m.to_member)
      and greatest(n.from_member, n.to_member) = greatest(m.from_member, m.to_member));
  delete from public.chat_typing where at < now() - interval '1 minute';
$$;

-- Everyone I may write to, with what is open between us. "now" lets the app
-- count down by the server's clock.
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
          'seconds', x.media_seconds, 'at', x.created_at, 'read', x.read_at is not null) order by x.created_at, x.id)
        from public.chat_messages x
        where (x.from_member = me and x.to_member = p.id) or (x.from_member = p.id and x.to_member = me)), '[]'::jsonb)
      ) order by p.created_at, p.id)
    from public.members p where p.shop_id = p_shop and private.chat_allowed(me, p.id)), '[]'::jsonb));
end $$;

create or replace function private.chat_send(p_shop uuid, p_to uuid, p_body text, p_kind text, p_data text, p_seconds int)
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
  insert into public.chat_messages (shop_id, from_member, to_member, body, media_kind, media_seconds)
  values (p_shop, me, p_to, v_body, p_kind, greatest(coalesce(p_seconds, 0), 0)) returning id into v;
  if p_kind is not null then insert into public.chat_media (message_id, data) values (v, p_data); end if;
  delete from public.chat_typing where from_member = me and to_member = p_to;
  return v;
end $$;

create or replace function private.chat_media(p_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare m public.chat_messages;
begin
  select * into m from public.chat_messages where id = p_id;
  if m.id is null or private.chat_me(m.shop_id) not in (m.from_member, m.to_member) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return (select data from public.chat_media where message_id = p_id);
end $$;

create or replace function private.chat_read(p_shop uuid, p_from uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := private.chat_me(p_shop);
begin
  update public.chat_messages set read_at = now() where from_member = p_from and to_member = me and read_at is null;
end $$;

create or replace function private.chat_typing(p_shop uuid, p_to uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := private.chat_me(p_shop);
begin
  if not private.chat_allowed(me, p_to) then raise exception 'not allowed' using errcode = '42501'; end if;
  insert into public.chat_typing (from_member, to_member) values (me, p_to)
  on conflict (from_member, to_member) do update set at = now();
end $$;

-- The receiver's phones, through the hub (kind 'notify' of v144).
create or replace function private.chat_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb; who text;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  select jsonb_agg(t.token) into toks from public.push_tokens t join public.members m on m.user_id = t.user_id
   where m.id = new.to_member and t.shop_id = new.shop_id;
  if toks is null then return new; end if;
  select split_part(email, '@', 1) into who from public.members where id = new.from_member;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'notify', 'to', 'shop', 'title', left(who, 80),
      'text', left(case when new.body <> '' then new.body when new.media_kind = 'voice' then 'رسالة صوتية' else 'صورة' end, 180),
      'tokens', toks),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop the message
end $$;
drop trigger if exists chat_push on public.chat_messages;
create trigger chat_push after insert on public.chat_messages for each row execute function private.chat_push();

create or replace function public.chat_state(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.chat_state(p_shop); $$;
create or replace function public.chat_send(p_shop uuid, p_to uuid, p_body text, p_kind text default null, p_data text default null, p_seconds int default 0) returns uuid
language sql security invoker set search_path = '' as $$ select private.chat_send(p_shop, p_to, p_body, p_kind, p_data, p_seconds); $$;
create or replace function public.chat_media(p_id uuid) returns text
language sql security invoker set search_path = '' as $$ select private.chat_media(p_id); $$;
create or replace function public.chat_read(p_shop uuid, p_from uuid) returns void
language sql security invoker set search_path = '' as $$ select private.chat_read(p_shop, p_from); $$;
create or replace function public.chat_typing(p_shop uuid, p_to uuid) returns void
language sql security invoker set search_path = '' as $$ select private.chat_typing(p_shop, p_to); $$;

do $$
declare f text;
begin
  foreach f in array array['chat_me(uuid)', 'chat_allowed(uuid, uuid)', 'chat_purge()', 'chat_push()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['chat_state(uuid)', 'chat_send(uuid, uuid, text, text, text, int)', 'chat_media(uuid)',
    'chat_read(uuid, uuid)', 'chat_typing(uuid, uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- Conversations nobody opens again are deleted too.
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('chat-purge-hourly', '23 * * * *', 'select private.chat_purge()');
  end if;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 179 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
