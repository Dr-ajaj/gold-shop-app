-- v153: «تجربة» = كاملة لمدة محدودة (قرار د. محمد 2026-12-19).
-- A trial shop gets everything the full plan opens (tools, auto prices, no
-- staff limit). The trial ends by the license date the hub sets (today + 7
-- days when the developer picks «تجربة»): once it passes, license_ok is
-- false, so plan_is_full is false and saving locks like any ended license.
-- Basic and full are unchanged; no shop's data changes.
create or replace function private.plan_is_full(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select s.plan in ('full', 'annual', 'permanent', 'trial') from public.shops s where s.id = p_shop), false)
    and private.license_ok(p_shop);
$$;
