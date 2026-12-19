-- v154 (2026-12-19): «ثيم شاشة الأسعار».
--
-- Decision (د. محمد, 2026-12-19): the shop's TV price screen has themes
-- (shop.json `screen_themes`; Dar Dahab: «dark» = original, «dardahab» = the
-- app's own colours). The owner picks one in the app (الإعدادات ← الأسعار),
-- and the developer from the hub (shop page). The choice is the shop setting
-- `screen_theme`; the screen reads it through screen_prices() and switches
-- by itself within a minute.
--
-- 1) screen_prices(): same as v149, plus 'screen_theme' in settings.
-- 2) admin_screen_theme(text): developer only (hub), writes the setting.
-- Nothing existing is changed or deleted. Safe to run twice. Not applied automatically.

create or replace function public.screen_prices()
returns jsonb language sql stable security definer set search_path = '' as $$
  with s as (select id from public.shops order by created_at limit 1)
  select jsonb_build_object(
    'gold', (select jsonb_build_object('taken_at', p.taken_at, 'gold', p.gold)
               from public.price_snapshots p, s
              where p.shop_id = s.id and p.gold <> '{}'::jsonb
              order by p.taken_at desc limit 1),
    'fx', (select jsonb_build_object('taken_at', p.taken_at, 'buy', p.usd_buy, 'sell', p.usd_sell)
             from public.price_snapshots p, s
            where p.shop_id = s.id and p.usd_buy is not null and p.usd_sell is not null
            order by p.taken_at desc limit 1),
    'settings', (select coalesce(jsonb_object_agg(t.key, t.value), '{}'::jsonb)
                   from public.shop_settings t, s
                  where t.shop_id = s.id
                    and t.key in ('manual_gold', 'manual_fx', 'conv_side', 'lira_mode', 'screen_theme'))
  );
$$;
revoke all on function public.screen_prices() from public;
grant execute on function public.screen_prices() to anon, authenticated;

create or replace function private.admin_screen_theme(p_theme text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_shop uuid;
begin
  perform private.require_developer();
  if p_theme is null or p_theme !~ '^[a-z0-9_]{1,32}$' then
    raise exception 'bad theme' using errcode = '22023';
  end if;
  select id into v_shop from public.shops order by created_at limit 1;
  if v_shop is null then raise exception 'no shop' using errcode = 'P0002'; end if;
  insert into public.shop_settings (shop_id, key, value)
  values (v_shop, 'screen_theme', to_jsonb(p_theme))
  on conflict (shop_id, key) do update set value = excluded.value;
  return jsonb_build_object('screen_theme', p_theme);
end $$;
revoke execute on function private.admin_screen_theme(text) from public, anon;
grant execute on function private.admin_screen_theme(text) to authenticated;

create or replace function public.admin_screen_theme(p_theme text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_screen_theme(p_theme); $$;
revoke execute on function public.admin_screen_theme(text) from public, anon;
grant execute on function public.admin_screen_theme(text) to authenticated;
