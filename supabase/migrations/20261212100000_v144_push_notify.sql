-- v144 «إشعار للموبايل» from the developer panel (REFERENCE: hub redesign + push).
-- The developer sends a message / theme / pause with the switch on: every
-- device of the shop that turned notifications on gets a phone notification,
-- through «قاعدة البيانات» (hub edge function `push`, kind 'notify').
-- Uses the Vault secrets of v143 (hub_push_url / hub_push_secret / hub_push_shop).

create or replace function private.admin_push_notify(p_shop uuid, p_title text, p_text text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb;
begin
  perform private.require_developer();
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then
    return jsonb_build_object('devices', 0, 'reason', 'no_hub');
  end if;
  select coalesce(jsonb_agg(t.token), '[]'::jsonb) into toks from public.push_tokens t
   where t.shop_id = p_shop and exists (select 1 from public.members m
     where m.shop_id = p_shop and m.user_id = t.user_id and m.active
       and not m.blocked_by_developer);
  if jsonb_array_length(toks) = 0 then return jsonb_build_object('devices', 0); end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'notify', 'to', 'shop',
      'title', left(coalesce(p_title, ''), 80), 'text', left(coalesce(p_text, ''), 180),
      'tokens', toks),
    timeout_milliseconds := 10000);
  return jsonb_build_object('devices', jsonb_array_length(toks));
end $$;

revoke execute on function private.admin_push_notify(uuid, text, text) from public, anon;
grant execute on function private.admin_push_notify(uuid, text, text) to authenticated;

create or replace function public.admin_push_notify(p_shop uuid, p_title text, p_text text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_push_notify(p_shop, p_title, p_text); $$;
revoke execute on function public.admin_push_notify(uuid, text, text) from public, anon;
grant execute on function public.admin_push_notify(uuid, text, text) to authenticated;
