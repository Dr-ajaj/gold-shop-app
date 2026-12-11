-- v143 (2026-12-12, decision of the developer): push notifications through
-- «قاعدة البيانات» (one Firebase project on the hub's Google account).
-- 1. Every signed-in app (web / Android) saves its Firebase token here.
-- 2. A new support message calls the hub (pg_net, after commit, never blocks
--    the insert): owner → developer's phones; developer reply → this shop's owners.
-- 3. The hub reads a shop's tokens (developer only) to send its own messages.
-- Vault secrets (set when connecting the shop to the hub, never in git):
--   hub_push_url, hub_push_secret, hub_push_shop. Missing → nothing is sent.

create extension if not exists pg_net with schema extensions;

create table if not exists public.push_tokens (
  token text primary key check (length(token) between 20 and 4096),
  user_id uuid references auth.users(id) on delete cascade,
  shop_id uuid references public.shops(id) on delete cascade,
  platform text,
  updated_at timestamptz not null default now()
);
create index if not exists push_tokens_shop_idx on public.push_tokens (shop_id);
alter table public.push_tokens enable row level security;
revoke all on public.push_tokens from anon, authenticated;

create or replace function private.register_push_token(p_shop uuid, p_token text, p_platform text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if (select auth.uid()) is null or not private.is_member(p_shop) then
    raise exception 'members only' using errcode = '42501';
  end if;
  insert into public.push_tokens (token, user_id, shop_id, platform)
  values (p_token, (select auth.uid()), p_shop, left(p_platform, 20))
  on conflict (token) do update set user_id = excluded.user_id, shop_id = excluded.shop_id,
    platform = excluded.platform, updated_at = now();
  -- a user keeps at most 10 devices
  delete from public.push_tokens t where t.user_id = (select auth.uid()) and t.token in (
    select token from public.push_tokens where user_id = (select auth.uid())
    order by updated_at desc offset 10);
  return jsonb_build_object('ok', true);
end $$;

create or replace function private.admin_push_tokens(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(t.token) from public.push_tokens t
    where p_shop is null or t.shop_id = p_shop), '[]'::jsonb);
end $$;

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
       where m.shop_id = new.shop_id and m.user_id = t.user_id and m.active
         and not m.blocked_by_developer and m.role = 'owner');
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

drop trigger if exists support_push on public.support_messages;
create trigger support_push after insert on public.support_messages
  for each row execute function private.support_push();

revoke execute on all functions in schema private from public, anon;
grant execute on all functions in schema private to authenticated;
revoke execute on function private.support_push() from authenticated;

create or replace function public.register_push_token(p_shop uuid, p_token text, p_platform text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.register_push_token(p_shop, p_token, p_platform); $$;
create or replace function public.admin_push_tokens(p_shop uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_push_tokens(p_shop); $$;
revoke execute on function public.register_push_token(uuid, text, text) from public, anon;
revoke execute on function public.admin_push_tokens(uuid) from public, anon;
grant execute on function public.register_push_token(uuid, text, text) to authenticated;
grant execute on function public.admin_push_tokens(uuid) to authenticated;
