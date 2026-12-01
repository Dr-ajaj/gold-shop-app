-- v1.2.1: developer pause («إيقاف مؤقت»), message to the owner, internal note.
--
-- Audit (server-side enforcement of developer-only actions):
-- * Every admin_* RPC runs private.require_developer() (security definer, checks
--   public.developers against the caller's confirmed auth e-mail).
-- * License columns on shops are guarded by private.guard_license() (owners
--   have an update policy on shops, so the trigger is what protects them);
--   this migration extends the guard to the new columns.
-- * Member blocks / owner grants are guarded by triggers (admin_license,
--   admin_owner_confirm).
-- * Gap fixed here: license_json() returned license_note to every member via
--   access_status(); the note is internal, so only the developer gets it now.

alter table public.shops
  add column if not exists license_paused boolean not null default false,
  add column if not exists owner_message text;

-- Paused shops are not usable (RLS denies data, like a suspended license).
create or replace function private.license_ok(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.shops s where s.id = p_shop and s.license_active and not s.license_paused
    and (s.license_type = 'permanent' or s.license_until >= (now() at time zone 'Asia/Damascus')::date));
$$;

create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active,
    'note', case when private.is_developer() then s.license_note else null end,
    'paused', s.license_paused, 'owner_message', s.owner_message,
    'members_used', (select count(*) from public.members m where m.shop_id = s.id and m.active and not m.blocked_by_developer))
  from public.shops s where s.id = p_shop;
$$;

create or replace function private.guard_license() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.license_type, new.license_until, new.license_active, new.license_note, new.license_paused, new.owner_message)
     is distinct from (old.license_type, old.license_until, old.license_active, old.license_note, old.license_paused, old.owner_message)
     and not private.is_developer() then
    raise exception 'only the developer can change the license' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function private.admin_set_pause(p_shop uuid, p_paused boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.shops set license_paused = coalesce(p_paused, false) where id = p_shop;
  if not found then raise exception 'shop not found' using errcode = 'P0002'; end if;
  return private.license_json(p_shop);
end $$;

create or replace function private.admin_set_owner_message(p_shop uuid, p_message text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  update public.shops set owner_message = nullif(left(trim(p_message), 1000), '') where id = p_shop;
  if not found then raise exception 'shop not found' using errcode = 'P0002'; end if;
  return private.license_json(p_shop);
end $$;

revoke execute on function private.admin_set_pause(uuid, boolean), private.admin_set_owner_message(uuid, text) from public, anon;
grant execute on function private.admin_set_pause(uuid, boolean), private.admin_set_owner_message(uuid, text) to authenticated;

create or replace function public.admin_set_pause(p_shop uuid, p_paused boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_pause(p_shop, p_paused); $$;
create or replace function public.admin_set_owner_message(p_shop uuid, p_message text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_owner_message(p_shop, p_message); $$;

revoke execute on function public.admin_set_pause(uuid, boolean), public.admin_set_owner_message(uuid, text) from public, anon;
grant execute on function public.admin_set_pause(uuid, boolean), public.admin_set_owner_message(uuid, text) to authenticated;

-- Non-developers get a generic refusal that does not name the feature.
create or replace function private.require_developer() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not private.is_developer() then raise exception 'not allowed' using errcode = '42501'; end if;
end $$;
