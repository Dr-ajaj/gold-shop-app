-- v198 — «شاشة الأسعار» link in the shop's own market (owner, 2026-12-28).
--
-- The price screen of the Saudi base app now has Dar Dahab's TV design (the
-- ounce, the karat table, a chart) and shows the market the shop works in.
-- The link page (`#/prices/…`, opened without an account) reads show_page():
--
-- 1. show_page(token) for a «شاشة الأسعار» link answers, besides what it
--    answered before (kind, dark, design, shop, at, gold):
--      * currency: 'SAR' or 'SYP', from the shop's setting `display_currency`
--        (the app stores it when the owner makes or changes the link); no
--        setting = 'SAR', exactly as before.
--      * ounce: dollars per troy ounce (SAR: the world price as before; SYP:
--        the Syrian 24-karat dollar gram × 31.1034768).
--      * fx: [buy, sell] of the dollar in lira (SYP only; typed rate first).
--      * history: [[time, 21-karat sell], …] of the last 24 hours in the
--        shown currency, oldest first, at most 300 points (the chart).
--    In SYP, gold is in lira: the authority's lira gram (24/21/18) when the
--    server stored it, else the dollar gram × the dollar rate on the shop's
--    side (conv_side), a typed price first, as the app's «أسعار اليوم».
--    SAR answers the same gold as before (riyals), so an older app is not
--    affected.
-- 2. server_version() = 198.
--
-- Reads only: prices, the shop's price settings and its name. Nothing is
-- written. Not applied by Claude. Paste in the SQL Editor of gold-saudi
-- (the Saudi base shops' server), after v187, v192 and v197. Safe to run twice.

create or replace function public.show_page(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.show_links; v_manual jsonb; v_side text; v_ounce numeric;
        v_cur text; v_mfx jsonb; v_fx_buy numeric; v_fx_sell numeric; v_conv numeric;
        v_gold jsonb; v_at timestamptz;
begin
  select * into l from public.show_links where token = upper(trim(p_token));
  if not found or not private.feature_open(l.shop_id, private.show_key(l.kind))
     or (l.kind <> 'prices' and not private.feature_open(l.shop_id, 'display_pieces')) then return null; end if;
  select value into v_manual from public.shop_settings where shop_id = l.shop_id and key = 'manual_gold';
  if v_manual = 'null'::jsonb then v_manual := null; end if;
  select case when value #>> '{}' = 'buy' then 'usd_buy' else 'usd_sell' end into v_side from public.shop_settings where shop_id = l.shop_id and key = 'price_pick';

  if l.kind = 'prices' then
    select upper(value #>> '{}') into v_cur from public.shop_settings where shop_id = l.shop_id and key = 'display_currency';
    if v_cur = 'SYP' then
      -- The dollar in lira: a typed rate first, else the newest Syrian one.
      select value into v_mfx from public.shop_settings where shop_id = l.shop_id and key = 'manual_fx';
      if v_mfx is not null and v_mfx <> 'null'::jsonb then
        v_fx_buy := (v_mfx ->> 'buy')::numeric; v_fx_sell := (v_mfx ->> 'sell')::numeric;
      else
        select p.usd_buy, p.usd_sell into v_fx_buy, v_fx_sell from public.price_snapshots p
         where p.shop_id = l.shop_id and p.source in ('sp_today', 'telegram', 'manual')
           and p.usd_buy is not null and p.usd_sell is not null
         order by p.taken_at desc limit 1;
      end if;
      v_conv := case when (select value #>> '{}' from public.shop_settings where shop_id = l.shop_id and key = 'conv_side') = 'buy' then v_fx_buy else v_fx_sell end;
      select p.gold, p.taken_at into v_gold, v_at from public.price_snapshots p
       where p.shop_id = l.shop_id and p.source in ('sp_today', 'telegram', 'manual') and p.gold <> '{}'::jsonb
       order by p.taken_at desc limit 1;
      return jsonb_build_object('kind', l.kind, 'dark', l.dark, 'design', l.design, 'currency', 'SYP',
        'shop', (select name_ar from public.shops where id = l.shop_id),
        'at', case when v_manual is null then v_at end,
        'ounce', round((v_gold -> '24' ->> 'usd_sell')::numeric * 31.1034768, 2),
        'fx', case when v_fx_buy is not null and v_fx_sell is not null then jsonb_build_array(v_fx_buy, v_fx_sell) end,
        'gold', (select coalesce(jsonb_object_agg(k, jsonb_build_array(round(b, 2), round(s, 2))), '{}'::jsonb)
                   from unnest(array[24, 22, 21, 18]) k
                   cross join lateral (select
                     case when v_manual -> k::text is not null then (v_manual -> k::text ->> 'usd_buy')::numeric * v_conv
                          else coalesce((v_gold -> k::text ->> 'syp_buy')::numeric, (v_gold -> k::text ->> 'usd_buy')::numeric * v_conv) end as b,
                     case when v_manual -> k::text is not null then (v_manual -> k::text ->> 'usd_sell')::numeric * v_conv
                          else coalesce((v_gold -> k::text ->> 'syp_sell')::numeric, (v_gold -> k::text ->> 'usd_sell')::numeric * v_conv) end as s) x
                  where b is not null and s is not null),
        'history', (select coalesce(jsonb_agg(jsonb_build_array(t, v) order by t), '[]'::jsonb) from (
                      select p.taken_at as t, round(coalesce((p.gold -> '21' ->> 'syp_sell')::numeric, (p.gold -> '21' ->> 'usd_sell')::numeric * v_conv), 2) as v
                        from public.price_snapshots p
                       where p.shop_id = l.shop_id and p.source in ('sp_today', 'telegram') and p.gold ? '21'
                         and p.taken_at > now() - interval '24 hours'
                       order by p.taken_at desc limit 300) h where v is not null));
    end if;
    v_ounce := private.world_ounce(interval '10 minutes');
    return jsonb_build_object('kind', l.kind, 'dark', l.dark, 'design', l.design, 'currency', 'SAR', 'shop', (select name_ar from public.shops where id = l.shop_id),
      'at', case when v_manual is null then (select at from private.world_gold) end,
      'ounce', v_ounce,
      'gold', (select coalesce(jsonb_object_agg(k, jsonb_build_array(
                 round(coalesce((v_manual -> k::text ->> 'usd_buy')::numeric, w) * 3.75, 2), round(coalesce((v_manual -> k::text ->> 'usd_sell')::numeric, w) * 3.75, 2))), '{}'::jsonb)
                 from unnest(array[24, 22, 21, 18]) k cross join lateral (select round(v_ounce / 31.1034768 * k / 24, 4) as w) g
                where coalesce((v_manual -> k::text ->> 'usd_sell')::numeric, w) is not null),
      'history', (select coalesce(jsonb_agg(jsonb_build_array(t, v) order by t), '[]'::jsonb) from (
                    select p.taken_at as t, round((p.gold -> '21' ->> 'usd_sell')::numeric * 3.75, 2) as v
                      from public.price_snapshots p
                     where p.shop_id = l.shop_id and p.source = 'world' and p.gold ? '21'
                       and p.taken_at > now() - interval '24 hours'
                     order by p.taken_at desc limit 300) h where v is not null));
  end if;

  v_ounce := private.world_ounce(interval '10 minutes');
  return jsonb_build_object(
    'kind', l.kind,
    'shop', (select name_ar from public.shops where id = l.shop_id),
    'customer', (select name from public.customers where id = l.customer_id and shop_id = l.shop_id),
    'seconds', l.seconds,
    'pieces', coalesce((
      select jsonb_agg(jsonb_build_object('name', p.name, 'category', p.category, 'karat', p.karat, 'weight', p.weight,
               'price', round(p.weight * (g.usd + p.making_usd) * 3.75),
               'photo', l.shop_id || '/' || p.photo_path) order by x.n)
        from unnest(l.pieces) with ordinality x(id, n)
        join public.display_pieces p on p.id = x.id and p.shop_id = l.shop_id and p.sale_id is null and p.deleted_at is null
        cross join lateral (select nullif(coalesce((v_manual -> p.karat::text ->> coalesce(v_side, 'usd_sell'))::numeric,
                                            round(v_ounce / 31.1034768 * p.karat / 24, 4)), 0) as usd) g), '[]'::jsonb));
end $$;
revoke all on function public.show_page(text) from public;
grant execute on function public.show_page(text) to anon, authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 198 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
