-- v178 «مراسلة الدعم»: pictures and voice messages, and the developer closing
-- a conversation, which deletes all of it. Safe to run twice.

alter table public.support_messages
  add column if not exists media_kind text check (media_kind in ('image', 'voice')),
  add column if not exists media_seconds int not null default 0;

-- The bytes (base64) stay apart so listing a conversation stays light.
create table if not exists public.support_media (
  message_id uuid primary key references public.support_messages(id) on delete cascade,
  data text not null check (length(data) between 1 and 40000000)
);
alter table public.support_media enable row level security;
revoke all on public.support_media from anon, authenticated;
-- No policies: only through the functions below.

-- The text of a message with no words (also what the notification says).
create or replace function private.support_put(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int, p_dev boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.support_messages;
begin
  if p_kind is null or p_kind not in ('image', 'voice') or coalesce(p_data, '') = '' then
    raise exception 'bad media' using errcode = '22023';
  end if;
  insert into public.support_messages (shop_id, user_id, email, body, from_developer, media_kind, media_seconds)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'),
          coalesce(nullif(trim(p_body), ''), case p_kind when 'voice' then 'رسالة صوتية' else 'صورة' end),
          p_dev, p_kind, greatest(coalesce(p_seconds, 0), 0))
  returning * into r;
  insert into public.support_media (message_id, data) values (r.id, p_data);
  return to_jsonb(r) - 'user_id';
end $$;

create or replace function private.support_send_media(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not (private.has_role(p_shop, array['owner']) and private.is_member(p_shop)) then
    raise exception 'owner only' using errcode = '42501';
  end if;
  if (select count(*) from public.support_messages x where x.shop_id = p_shop and not x.from_developer
        and x.created_at > now() - interval '1 hour') >= 20 then
    raise exception 'too many messages' using errcode = '54000';
  end if;
  return private.support_put(p_shop, p_body, p_kind, p_data, p_seconds, false);
end $$;

create or replace function private.admin_support_send_media(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.support_messages set read_at = now()
   where shop_id = p_shop and not from_developer and read_at is null;
  return private.support_put(p_shop, p_body, p_kind, p_data, p_seconds, true);
end $$;

create or replace function private.support_media(p_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid;
begin
  select shop_id into v_shop from public.support_messages where id = p_id;
  if not (private.is_developer() or (v_shop is not null and private.has_role(v_shop, array['owner']) and private.is_member(v_shop))) then
    raise exception 'owner only' using errcode = '42501';
  end if;
  return (select data from public.support_media where message_id = p_id);
end $$;

create or replace function private.admin_support_close(p_shop uuid)
returns int language plpgsql security definer set search_path = '' as $$
declare k int;
begin
  perform private.require_developer();
  delete from public.support_messages where shop_id = p_shop;
  get diagnostics k = row_count;
  return k;
end $$;

create or replace function public.support_send_media(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int default 0) returns jsonb
language sql security invoker set search_path = '' as $$ select private.support_send_media(p_shop, p_body, p_kind, p_data, p_seconds); $$;
create or replace function public.admin_support_send_media(p_shop uuid, p_body text, p_kind text, p_data text, p_seconds int default 0) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_support_send_media(p_shop, p_body, p_kind, p_data, p_seconds); $$;
create or replace function public.support_media(p_id uuid) returns text
language sql security invoker set search_path = '' as $$ select private.support_media(p_id); $$;
create or replace function public.admin_support_close(p_shop uuid) returns int
language sql security invoker set search_path = '' as $$ select private.admin_support_close(p_shop); $$;

do $$
declare f text;
begin
  foreach f in array array['support_put(uuid, text, text, text, int, boolean)', 'support_send_media(uuid, text, text, text, int)',
    'admin_support_send_media(uuid, text, text, text, int)', 'support_media(uuid)', 'admin_support_close(uuid)'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['support_send_media(uuid, text, text, text, int)',
    'admin_support_send_media(uuid, text, text, text, int)', 'support_media(uuid)', 'admin_support_close(uuid)'] loop
    execute format('grant execute on function private.%s to authenticated', f);
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 178 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
