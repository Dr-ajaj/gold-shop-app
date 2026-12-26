-- v180: the hub's switches and the shop's name reach the shop.
--
-- 1. A tool the developer opened for a shop ('on') is open even while the tool
--    is not released on that server. `released` now only decides what the plan
--    opens by itself. Nothing changes for 'off' or 'auto'.
-- 2. admin_set_shop_name: the name typed in the hub. Apps already read it with
--    access_status (license.name_ar).
--
-- Deletes nothing. Safe to run twice. Not applied automatically.

create or replace function private.feature_open(p_shop uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case
      when o.state is not null then o.state = 'on'
      when not f.released then false
      else f.always_open or (f.full_plan and private.plan_is_full(p_shop))
    end
    from public.features f
    left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key
    where f.key = p_key), false);
$$;

create or replace function private.admin_set_shop_name(p_shop uuid, p_name text)
returns text language plpgsql security definer set search_path = '' as $$
declare v text := trim(coalesce(p_name, ''));
begin
  perform private.require_developer();
  if v = '' or length(v) > 80 then raise exception 'bad name' using errcode = '22023'; end if;
  update public.shops set name_ar = v where id = p_shop;
  if not found then raise exception 'unknown shop' using errcode = '22023'; end if;
  return v;
end $$;

create or replace function public.admin_set_shop_name(p_shop uuid, p_name text) returns text
language sql security invoker set search_path = '' as $$ select private.admin_set_shop_name(p_shop, p_name); $$;

revoke execute on function private.admin_set_shop_name(uuid, text) from public, anon;
grant execute on function private.admin_set_shop_name(uuid, text) to authenticated;
revoke execute on function public.admin_set_shop_name(uuid, text) from public, anon;
grant execute on function public.admin_set_shop_name(uuid, text) to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 180 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
