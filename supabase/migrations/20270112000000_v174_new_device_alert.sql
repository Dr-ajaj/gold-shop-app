-- v174: tell the developer at once when a device signs in for the first time.
-- Uses the Vault secrets of v143 (hub_push_url / hub_push_secret /
-- hub_push_shop). Missing → nothing is sent. Needs the hub push function that
-- knows kind 'device'.

create or replace function private.new_device_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'device', 'to', 'developer',
      'text', left(concat_ws(' · ', new.email, coalesce(new.label, new.platform)), 180)),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop a sign-in
end $$;

drop trigger if exists new_device_push on public.client_devices;
create trigger new_device_push after insert on public.client_devices
  for each row execute function private.new_device_push();

revoke execute on function private.new_device_push() from public, anon, authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 174 $$;
