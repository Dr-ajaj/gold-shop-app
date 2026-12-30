-- دار دهب: «الدعم الفني» الجديد (طلب، قبول، محادثة، إنهاء). آمن يتشغّل مرتين.
-- ما بيمسح شي هلأ، والتطبيق المركّب حالياً بيضل شغّال متل ما هو.
begin;
alter table public.support_messages
  add column if not exists member_id uuid references public.members(id) on delete cascade,
  add column if not exists media_kind text check (media_kind in ('image','voice')),
  add column if not exists media_seconds int not null default 0,
  add column if not exists media_wave text check (media_wave ~ '^[0-9a-f]{1,64}$'),
  add column if not exists reply_to uuid references public.support_messages(id) on delete set null;
create index if not exists support_messages_reply_idx on public.support_messages (reply_to) where reply_to is not null;
create table if not exists public.support_media (
  message_id uuid primary key references public.support_messages(id) on delete cascade,
  data text not null check (length(data) between 1 and 40000000));
create table if not exists public.support_chat_sessions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  member_id uuid references public.members(id) on delete cascade,
  subject text check (length(subject) <= 120),
  status text not null default 'pending' check (status in ('pending','active','ended','expired','cancelled')),
  requested_at timestamptz not null default now(),
  accepted_at timestamptz,
  ended_at timestamptz,
  seconds int check (seconds >= 0),
  by_developer boolean not null default false,
  seen boolean not null default false);
create unique index if not exists support_chat_sessions_live_idx on public.support_chat_sessions
  (shop_id, coalesce(member_id, '00000000-0000-0000-0000-000000000000'::uuid)) where status in ('pending','active');
create index if not exists support_chat_sessions_shop_idx on public.support_chat_sessions (shop_id, requested_at desc);
alter table public.support_media enable row level security;
alter table public.support_chat_sessions enable row level security;
revoke all on public.support_media, public.support_chat_sessions from public, anon, authenticated;
-- بيعمل التابع الداخلي، وبابه للتطبيق إذا p_open.
create or replace function pg_temp.f(p_open boolean, n text, a text, r text, b text) returns void language plpgsql as $f$
declare s text;
begin
  execute format('create or replace function private.%s(%s) returns %s language plpgsql security definer set search_path = '''' as %L', n, a, r, b);
  execute format('revoke execute on function private.%s from public, anon, authenticated', n);
  if not p_open then return; end if;
  execute format('create or replace function public.%s(%s) returns %s language sql set search_path = '''' as %L',
    n, a, r, format('select private.%s(%s)', n, regexp_replace(a, '(p_\w+)[^,]*', '\1', 'g')));
  execute format('revoke execute on function public.%s from public, anon', n);
  foreach s in array array['private','public'] loop
    execute format('grant execute on function %s.%s to authenticated', s, n);
  end loop;
end $f$;
select pg_temp.f(false, 'support_owner', 'p_shop uuid', 'void', $$
begin
  if not (private.has_role(p_shop, array['owner']) and private.is_member(p_shop)) then
    raise exception 'owner only' using errcode = '42501';
  end if;
end $$);
-- طلب ما انقبل خلال ٣٠ دقيقة بينتهي.
select pg_temp.f(false, 'support_chat_expire', '', 'void', $$
begin
  update public.support_chat_sessions set status = 'expired', ended_at = requested_at + interval '30 minutes', subject = null
   where status = 'pending' and requested_at < now() - interval '30 minutes';
end $$);
select pg_temp.f(false, 'support_chat_json', 's public.support_chat_sessions', 'jsonb', $$ begin return to_jsonb(s) - 'by_developer' - 'seen' || '{"on":true,"wait_minutes":30}'; end $$);
select pg_temp.f(false, 'support_put', 'p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int, p_wave text, p_reply uuid, p_dev boolean', 'jsonb', $$
declare r public.support_messages; b text := trim(coalesce(p_body, ''));
begin
  if not exists (select 1 from public.support_chat_sessions where shop_id = p_shop and member_id is null and status = 'active') then
    raise exception 'no session' using errcode = '42501', hint = 'support_session';
  end if;
  if length(b) > 2000 or (p_kind is null and b = '')
    or (p_kind is not null and (p_kind not in ('image','voice') or coalesce(p_data, '') = ''))
    or (p_reply is not null and not exists (select 1 from public.support_messages where id = p_reply and shop_id = p_shop)) then
    raise exception 'bad message' using errcode = '22023';
  end if;
  insert into public.support_messages (shop_id, user_id, email, body, from_developer, media_kind, media_seconds, media_wave, reply_to)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'),
    coalesce(nullif(b, ''), case p_kind when 'voice' then 'رسالة صوتية' else 'صورة' end),
    p_dev, p_kind, greatest(coalesce(p_seconds, 0), 0), case when p_kind = 'voice' then nullif(p_wave, '') end, p_reply)
  returning * into r;
  if p_kind is not null then insert into public.support_media values (r.id, p_data); end if;
  return to_jsonb(r) - 'user_id';
end $$);
-- ---------- المحل ----------
select pg_temp.f(true, 'support_write', 'p_shop uuid, p_body text, p_kind text default null, p_data text default null, p_seconds int default 0, p_wave text default null, p_reply uuid default null', 'jsonb', $$
begin
  perform private.support_owner(p_shop);
  if (select count(*) from public.support_messages where shop_id = p_shop and not from_developer
      and created_at > now() - interval '1 hour') >= 60 then
    raise exception 'too many messages' using errcode = '54000';
  end if;
  return private.support_put(p_shop, p_body, p_kind, p_data, p_seconds, p_wave, p_reply, false);
end $$);
select pg_temp.f(true, 'support_media', 'p_id uuid', 'text', $$
begin
  if not private.is_developer() then
    perform private.support_owner((select shop_id from public.support_messages where id = p_id));
  end if;
  return (select data from public.support_media where message_id = p_id);
end $$);
select pg_temp.f(true, 'support_chat_state', 'p_shop uuid', 'jsonb', $$
declare s public.support_chat_sessions;
begin
  perform private.support_owner(p_shop);
  perform private.support_chat_expire();
  select * into s from public.support_chat_sessions
   where shop_id = p_shop and member_id is null and (status in ('pending','active') or not seen)
   order by requested_at desc limit 1;
  if s.id is null then return '{"on":true,"status":"none"}'; end if;
  return private.support_chat_json(s);
end $$);
select pg_temp.f(true, 'support_chat_request', 'p_shop uuid, p_subject text default null', 'jsonb', $$
begin
  perform private.support_owner(p_shop);
  perform private.support_chat_expire();
  if not exists (select 1 from public.support_chat_sessions where shop_id = p_shop and member_id is null and status in ('pending','active')) then
    if (select count(*) from public.support_chat_sessions where shop_id = p_shop and not by_developer
        and requested_at > now() - interval '1 hour') >= 6 then
      raise exception 'too many requests' using errcode = '54000';
    end if;
    update public.support_chat_sessions set seen = true where shop_id = p_shop and not seen;
    insert into public.support_chat_sessions (shop_id, subject)
    values (p_shop, nullif(left(trim(coalesce(p_subject, '')), 120), ''));
  end if;
  return private.support_chat_state(p_shop);
end $$);
select pg_temp.f(true, 'support_chat_cancel', 'p_shop uuid', 'jsonb', $$
begin
  perform private.support_owner(p_shop);
  update public.support_chat_sessions set status = 'cancelled', ended_at = now(), subject = null, seen = true
   where shop_id = p_shop and status = 'pending';
  return private.support_chat_state(p_shop);
end $$);
select pg_temp.f(true, 'support_chat_seen', 'p_shop uuid', 'jsonb', $$
begin
  perform private.support_owner(p_shop);
  update public.support_chat_sessions set seen = true
   where shop_id = p_shop and status not in ('pending','active') and not seen;
  return private.support_chat_state(p_shop);
end $$);
-- ---------- قاعدة البيانات ----------
select pg_temp.f(true, 'admin_support_people', '', 'jsonb', $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(jsonb_build_object('shop_id', id, 'shop_name', name_ar, 'member_id', null, 'name', null, 'role', 'owner')
    order by customer_no) from public.shops), '[]');
end $$);
select pg_temp.f(true, 'admin_support_all', '', 'jsonb', $$ begin return private.admin_support_inbox(); end $$);
select pg_temp.f(true, 'admin_support_read', 'p_shop uuid, p_member uuid', 'void', $$
begin
  perform private.require_developer();
  update public.support_messages set read_at = now()
   where shop_id = p_shop and member_id is not distinct from p_member and not from_developer and read_at is null;
end $$);
select pg_temp.f(true, 'admin_support_write', 'p_shop uuid, p_member uuid, p_body text, p_kind text default null, p_data text default null, p_seconds int default 0, p_wave text default null, p_reply uuid default null', 'jsonb', $$
begin
  perform private.admin_support_read(p_shop, p_member);
  if p_member is not null then raise exception 'owner only' using errcode = '42501'; end if;
  return private.support_put(p_shop, p_body, p_kind, p_data, p_seconds, p_wave, p_reply, true);
end $$);
select pg_temp.f(true, 'admin_support_close', 'p_shop uuid', 'int', $$
declare k int;
begin
  perform private.require_developer();
  delete from public.support_messages where shop_id = p_shop;
  get diagnostics k = row_count;
  return k;
end $$);
select pg_temp.f(true, 'admin_support_chat_sessions', '', 'jsonb', $$
begin
  perform private.require_developer();
  perform private.support_chat_expire();
  return coalesce((select jsonb_agg(private.support_chat_json(c) || jsonb_build_object('shop_name', s.name_ar, 'member_role', 'owner')
      order by c.requested_at)
    from public.support_chat_sessions c join public.shops s on s.id = c.shop_id where c.status in ('pending','active')), '[]');
end $$);
select pg_temp.f(true, 'admin_support_chat_accept', 'p_id uuid', 'jsonb', $$
declare s public.support_chat_sessions;
begin
  perform private.require_developer();
  perform private.support_chat_expire();
  update public.support_chat_sessions set status = 'active', accepted_at = now() where id = p_id and status = 'pending';
  select * into s from public.support_chat_sessions where id = p_id and status = 'active';
  if s.id is null then raise exception 'request gone' using errcode = '22023', hint = 'support_session_gone'; end if;
  return private.support_chat_json(s);
end $$);
select pg_temp.f(true, 'admin_support_chat_open', 'p_shop uuid, p_member uuid default null', 'jsonb', $$
declare v uuid;
begin
  perform private.require_developer();
  if p_member is not null then raise exception 'owner only' using errcode = '42501'; end if;
  perform private.support_chat_expire();
  select id into v from public.support_chat_sessions where shop_id = p_shop and member_id is null and status in ('pending','active');
  if v is null then
    update public.support_chat_sessions set seen = true where shop_id = p_shop and not seen;
    insert into public.support_chat_sessions (shop_id, status, accepted_at, by_developer)
    values (p_shop, 'active', now(), true) returning id into v;
  end if;
  return private.admin_support_chat_accept(v);
end $$);
-- الإنهاء بيمسح رسائل هالمحادثة بس، وبيضل سطر: إيمتى وقديش.
select pg_temp.f(true, 'admin_support_chat_end', 'p_id uuid', 'jsonb', $$
declare s public.support_chat_sessions; k int := 0;
begin
  perform private.require_developer();
  update public.support_chat_sessions set ended_at = now(), subject = null,
    status = case status when 'active' then 'ended' else 'expired' end,
    seconds = case status when 'active' then greatest(0, extract(epoch from now() - accepted_at)::int) end
   where id = p_id and status in ('pending','active') returning * into s;
  if s.id is null then raise exception 'no live session' using errcode = '22023', hint = 'support_session_gone'; end if;
  if s.status = 'ended' then k := private.admin_support_close(s.shop_id); end if;
  return private.support_chat_json(s) || jsonb_build_object('deleted', k,
    'shop_name', (select name_ar from public.shops where id = s.shop_id));
end $$);
-- إشعار: الطلب بيرن عند المطوّر، والقبول بيرن عند صاحب المحل.
select pg_temp.f(false, 'support_chat_push', '', 'trigger', $$
declare v jsonb; toks jsonb := '[]'; dev boolean := new.status = 'pending';
begin
  if not (dev and tg_op = 'INSERT' or tg_op = 'UPDATE' and new.status = 'active' and old.status = 'pending') then return new; end if;
  select jsonb_object_agg(name, decrypted_secret) into v from vault.decrypted_secrets
   where name in ('hub_push_url','hub_push_secret','hub_push_shop') and decrypted_secret is not null;
  if v is null or not v ?& array['hub_push_url','hub_push_secret','hub_push_shop'] then return new; end if;
  if not dev then
    select coalesce(jsonb_agg(t.token), '[]') into toks from public.push_tokens t
     where t.shop_id = new.shop_id and exists (select 1 from public.members m where m.shop_id = new.shop_id
       and m.user_id = t.user_id and m.active and not m.blocked_by_developer and m.role = 'owner');
  end if;
  perform net.http_post(url := v ->> 'hub_push_url',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', v ->> 'hub_push_secret'),
    body := jsonb_build_object('shop', v ->> 'hub_push_shop', 'kind', 'support',
      'to', case when dev then 'developer' else 'shop' end,
      'text', case when dev then left('طلب محادثة دعم' || coalesce(': ' || new.subject, ''), 180)
        else 'الدعم الفني جاهز، افتح المحادثة' end,
      'tokens', toks), timeout_milliseconds := 10000);
  return new;
exception when others then
  return new;
end $$);
drop trigger if exists support_chat_push on public.support_chat_sessions;
create trigger support_chat_push after insert or update of status on public.support_chat_sessions
  for each row execute function private.support_chat_push();
commit;
notify pgrst, 'reload schema';
