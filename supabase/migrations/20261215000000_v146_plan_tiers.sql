-- v146: two subscription tiers for a shop: basic (عادية) and full (كاملة).
-- Needs v145 first. Only the plan list changes: the licence columns, the
-- tools and the calculation are untouched.
-- * basic: new tools stay locked until the developer opens them per shop.
-- * full: every released tool opens by itself (same as annual/permanent).
-- * trial stays. The old values monthly/annual/permanent are still accepted
--   so nothing already saved breaks (monthly = basic, annual/permanent = full).

alter table public.shops drop constraint if exists shops_plan_check;
alter table public.shops add constraint shops_plan_check
  check (plan is null or plan in ('trial', 'basic', 'full', 'monthly', 'annual', 'permanent'));

create or replace function private.plan_is_full(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select s.plan in ('full', 'annual', 'permanent') from public.shops s where s.id = p_shop), false)
    and private.license_ok(p_shop);
$$;

create or replace function private.admin_set_plan(p_shop uuid, p_plan text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if p_plan is not null and p_plan not in ('trial', 'basic', 'full', 'monthly', 'annual', 'permanent') then
    raise exception 'bad plan' using errcode = '22023'; end if;
  update public.shops set plan = p_plan where id = p_shop;
  if not found then raise exception 'unknown shop' using errcode = '22023'; end if;
  return private.admin_features(p_shop);
end $$;

revoke execute on function private.plan_is_full(uuid) from public, anon;
revoke execute on function private.admin_set_plan(uuid, text) from public, anon;
grant execute on function private.plan_is_full(uuid) to authenticated;
grant execute on function private.admin_set_plan(uuid, text) to authenticated;
