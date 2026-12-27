-- v1.78 — «وضع الخصوصية» removed: tech support (the developer account)
-- always sees the shop's numbers. This is disclosed to the shop owner in the
-- contract and terms of use (user decision 2026-12-27).
--
-- * every shop: support_numbers_visible = true; new shops start true.
-- * guard: the value can no longer be switched off by anyone.
-- * owner_set_support_access stays (old apps call it) but always keeps true.

create or replace function private.guard_support_access() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.support_numbers_visible := true;
  return new;
end $$;

alter table public.shops alter column support_numbers_visible set default true;
update public.shops set support_numbers_visible = true where not support_numbers_visible;

create or replace function private.owner_set_support_access(p_shop uuid, p_visible boolean)
returns boolean language sql volatile security definer set search_path = '' as $$
  select true;
$$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 178 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
