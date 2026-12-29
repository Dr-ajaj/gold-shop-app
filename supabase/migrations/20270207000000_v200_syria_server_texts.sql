-- v200 — the server's own texts follow the shop's market (owner, 2026-12-29).
--
-- A Syrian shop on the Saudi base (مجوهرات الجود, country SY) works in the
-- new Syrian pound: its app shows lira, «غ» and the Syrian sites' prices. The
-- server still wrote its own messages the Saudi way. From here, a shop whose
-- setting `display_currency` is 'SYP' (the app keeps it once the owner uses a
-- link, the price alert or «ملخص اليوم») gets:
--
-- 1. «ملخص اليوم» (v184 / v190, private.day_summary_text): the weight in «غ»,
--    what was received in lira at the shop's dollar (a typed rate first, else
--    the newest Syrian one, the sell side, as the app's own lira), dollars
--    when no rate is known; the drawer's difference in its lira drawers
--    (cash_syp, shamcash_syp …), any other drawer as «فرق بعملة أخرى».
-- 2. «تنبيه السعر» (v187, private.price_targets_check): the targets are
--    dollars per gram there (the app's Syrian market types dollars) and are
--    checked against the shop's own Syrian dollar gram (a typed price first,
--    else the newest Syrian snapshot of the last 3 hours), as the app checks
--    them, not against the world price; the message says «$ للغرام».
--    A lira shop is checked even when the world price cannot be read.
-- 3. «المعرض الحي» / «الألبوم الخاص» (v187 / v198, public.show_page): the
--    pieces are priced from the Syrian dollar gram, in lira at the shop's
--    dollar ('currency': 'SYP'), in dollars when no rate is known
--    ('currency': 'USD'). Riyal shops answer exactly as before, now with
--    'currency': 'SAR' too. The price screen (kind 'prices') is v198's, unchanged.
-- 4. server_version() = 200.
--
-- Riyal shops (no setting, or any other currency) keep every text, number and
-- check exactly as before. Writes nothing but what the functions wrote before.
-- Not applied by Claude. Paste in the SQL Editor of gold-saudi (the Saudi
-- base shops' server), after v198 (and v199 if there is one). Safe to run twice.

-- ================================================================ 0. helpers
-- The shop works in the Syrian pound.
create or replace function private.shop_lira(p_shop uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select upper(value #>> '{}') = 'SYP' from public.shop_settings where shop_id = p_shop and key = 'display_currency'), false)
$$;

-- Lira per dollar as the app shows it (the sell side): a typed rate first,
-- else the newest Syrian one. Null = none known.
create or replace function private.shop_fx(p_shop uuid) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb; r numeric;
begin
  select value into v from public.shop_settings where shop_id = p_shop and key = 'manual_fx';
  if v is not null and v <> 'null'::jsonb then r := nullif((v ->> 'sell')::numeric, 0); end if;
  if r is null then
    select nullif(p.usd_sell, 0) into r from public.price_snapshots p
     where p.shop_id = p_shop and p.source in ('sp_today', 'telegram', 'manual') and p.usd_sell is not null
     order by p.taken_at desc limit 1;
  end if;
  return r;
end $$;

-- The shop's Syrian dollar gram of [p_karat] on [p_side] ('usd_buy' / 'usd_sell'):
-- a typed price first, else the newest Syrian snapshot younger than [p_age].
create or replace function private.shop_syrian_gram(p_shop uuid, p_karat int, p_side text, p_age interval) returns numeric
language plpgsql stable security definer set search_path = '' as $$
declare v jsonb; r numeric;
begin
  select value into v from public.shop_settings where shop_id = p_shop and key = 'manual_gold';
  if v is not null and v <> 'null'::jsonb then r := nullif((v -> p_karat::text ->> p_side)::numeric, 0); end if;
  if r is null then
    select nullif((p.gold -> p_karat::text ->> p_side)::numeric, 0) into r from public.price_snapshots p
     where p.shop_id = p_shop and p.source in ('sp_today', 'telegram', 'manual') and p.gold ? p_karat::text
       and p.taken_at > now() - p_age
     order by p.taken_at desc limit 1;
  end if;
  return r;
end $$;

-- Lira as the app writes it: a whole number with thousands apart.
create or replace function private.lira_text(p numeric) returns text
language sql immutable set search_path = '' as $$ select to_char(round(p), 'FM999,999,999,999,990') $$;

revoke all on function private.shop_lira(uuid), private.shop_fx(uuid), private.shop_syrian_gram(uuid, int, text, interval), private.lira_text(numeric) from public, anon, authenticated;

-- ================================================================ 1. ملخص اليوم
create or replace function private.day_cash_text(p_shop uuid, p_day date, p_branch uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare c public.cash_closes; keys int; diff numeric; other boolean;
  v_lira boolean := private.shop_lira(p_shop);
  v_like text := case when private.shop_lira(p_shop) then '%\_syp' else '%\_sar' end;
  v_unit text := case when private.shop_lira(p_shop) then ' ل.س' else ' ر.س' end;
begin
  select * into c from public.cash_closes x
   where x.shop_id = p_shop and x.date = p_day and x.deleted_at is null
     and (p_branch is null or private.branch_id_of(p_shop, x.id) = p_branch)
   order by x.created_at desc limit 1;
  if c.id is null then return 'لم يُغلق اليوم'; end if;
  -- Only the drawers of the shop's own currency that were counted.
  select count(*), coalesce(sum((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)), 0)
    into keys, diff from jsonb_object_keys(c.counted) k where k like v_like;
  select exists (select 1 from jsonb_object_keys(c.counted) k
   where k not like v_like and abs((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)) >= 0.01) into other;
  return case
    when diff <= -0.01 then 'ناقص ' || case when v_lira then private.lira_text(-diff) else to_char(-diff, 'FM999999990.00') end || v_unit
    when diff >= 0.01 then 'زائد ' || case when v_lira then private.lira_text(diff) else to_char(diff, 'FM999999990.00') end || v_unit
    when other then 'يوجد فرق بعملة أخرى'
    else 'مطابق' end;
end $$;
revoke all on function private.day_cash_text(uuid, date, uuid) from public, anon, authenticated;

create or replace function private.day_summary_text(p_shop uuid, p_day date) returns text
language plpgsql stable security definer set search_path = '' as $$
declare n int; w numeric; usd numeric; t text; b record;
  v_cash boolean := private.feature_open(p_shop, 'cashbox');
  v_many boolean := private.feature_open(p_shop, 'branches') and (select count(*) from public.branches where shop_id = p_shop) > 1;
  v_lira boolean := private.shop_lira(p_shop);
  v_fx numeric := case when private.shop_lira(p_shop) then private.shop_fx(p_shop) end;
  v_unit text;
begin
  -- Riyals at the app's peg; lira at the shop's dollar; dollars without one.
  v_unit := case when not v_lira then ' ر.س' when v_fx is null then ' $' else ' ل.س' end;
  select count(*), coalesce(sum(s.weight), 0), coalesce(sum(s.received_usd), 0) into n, w, usd
    from public.sales s
   where s.shop_id = p_shop and s.date = p_day and s.deleted_at is null and s.returned_at is null;
  t := case when n = 0 then 'لا توجد مبيعات اليوم'
       else 'المبيعات: ' || n || ' · الوزن: ' || to_char(w, 'FM999999990.00') || case when v_lira then ' غ' else ' جم' end
            || ' · المستلم: ' || case when not v_lira then to_char(usd * 3.75, 'FM999999990.00')
                                      when v_fx is null then to_char(usd, 'FM999999990.00')
                                      else private.lira_text(usd * v_fx) end || v_unit end;
  if not v_many then
    return t || case when v_cash then E'\n' || 'الصندوق: ' || private.day_cash_text(p_shop, p_day, null) else '' end;
  end if;
  for b in select x.id, x.name from public.branches x where x.shop_id = p_shop order by x.main desc, x.created_at loop
    select count(*), coalesce(sum(s.received_usd), 0) into n, usd
      from public.sales s
     where s.shop_id = p_shop and s.date = p_day and s.deleted_at is null and s.returned_at is null
       and private.branch_id_of(p_shop, s.id) = b.id;
    t := t || E'\n' || b.name || ': ' || n
           || case when n > 0 then ' بـ ' || case when not v_lira then to_char(usd * 3.75, 'FM999999990.00')
                                                when v_fx is null then to_char(usd, 'FM999999990.00')
                                                else private.lira_text(usd * v_fx) end || v_unit else '' end
           || case when v_cash then ' · الصندوق ' || private.day_cash_text(p_shop, p_day, b.id) else '' end;
  end loop;
  -- A notification holds 180 letters: many branches are told in fewer words.
  return case when char_length(t) > 180 then replace(replace(replace(t, ' ر.س', ''), ' ل.س', ''), ' · الصندوق ', ' · ') else t end;
end $$;
revoke execute on function private.day_summary_text(uuid, date) from public, anon, authenticated;

-- ================================================================ 2. تنبيه السعر
create or replace function private.price_targets_check(p_ounce numeric) returns integer
language plpgsql security definer set search_path = '' as $$
declare r record; n integer := 0; url text; secret text; shop text; toks jsonb; v_title text;
  -- A broken answer is not a price: riyal shops wait for the next one.
  v_ounce numeric := case when p_ounce between 500 and 50000 then p_ounce end;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  select title_ar into v_title from public.features where key = 'opportunity';
  for r in
    with open_t as (select t.id, t.shop_id, t.karat, private.shop_lira(t.shop_id) as lira from public.price_targets t
                    where t.hit_at is null and private.feature_open(t.shop_id, 'opportunity')),
         now_at as (select o.id, o.lira,
                      case when o.lira then private.shop_syrian_gram(o.shop_id, o.karat, 'usd_sell', interval '3 hours')
                           else round(v_ounce / 31.1034768 * o.karat / 24, 4) end as gram
                      from open_t o)
    update public.price_targets t set hit_at = now() from now_at a
    where a.id = t.id and t.hit_at is null and a.gram is not null and case when t.down then a.gram <= t.usd else a.gram >= t.usd end
    returning t.shop_id, t.karat, t.down, a.gram, a.lira
  loop
    n := n + 1;
    begin
      select jsonb_agg(p.token) into toks from public.push_tokens p join public.members m on m.user_id = p.user_id and m.shop_id = p.shop_id
       where p.shop_id = r.shop_id and m.role = 'owner' and m.active;
      continue when url is null or secret is null or shop is null or toks is null;
      perform net.http_post(
        url := url,
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
        body := jsonb_build_object('shop', shop, 'kind', 'notify', 'to', 'shop', 'title', v_title,
          'text', case when r.lira
                    then format('%s عيار %s إلى %s $ للغرام', case when r.down then 'انخفض' else 'ارتفع' end, r.karat, to_char(r.gram, 'FM999990.00'))
                    else format('%s عيار %s إلى %s ر.س للجرام', case when r.down then 'انخفض' else 'ارتفع' end, r.karat, to_char(r.gram * 3.75, 'FM999990.00')) end,
          'tokens', toks),
        timeout_milliseconds := 10000);
    exception when others then null; -- a push must never undo the mark
    end;
  end loop;
  return n;
end $$;

create or replace function private.price_targets_run() returns integer
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.price_targets t where t.hit_at is null and private.feature_open(t.shop_id, 'opportunity')) then return 0; end if;
  -- The world price is read only when a riyal shop waits on it.
  return private.price_targets_check(case when exists (select 1 from public.price_targets t
      where t.hit_at is null and private.feature_open(t.shop_id, 'opportunity') and not private.shop_lira(t.shop_id))
    then private.world_ounce(interval '9 minutes') end);
end $$;
revoke execute on function private.price_targets_check(numeric), private.price_targets_run() from public, anon, authenticated;

-- ================================================================ 3. link pages
-- v198's show_page, the same for the price screen; the pieces of a lira shop
-- in lira (or dollars), the currency said in every answer.
create or replace function public.show_page(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.show_links; v_manual jsonb; v_side text; v_ounce numeric;
        v_cur text; v_mfx jsonb; v_fx_buy numeric; v_fx_sell numeric; v_conv numeric;
        v_gold jsonb; v_at timestamptz; v_fx numeric;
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

  -- The pieces of a lira shop: the Syrian dollar gram (typed first, as the
  -- app's «المعروضات»), × the shop's dollar; dollars when it has none.
  if private.shop_lira(l.shop_id) then
    v_fx := private.shop_fx(l.shop_id);
    return jsonb_build_object(
      'kind', l.kind,
      'currency', case when v_fx is null then 'USD' else 'SYP' end,
      'shop', (select name_ar from public.shops where id = l.shop_id),
      'customer', (select name from public.customers where id = l.customer_id and shop_id = l.shop_id),
      'seconds', l.seconds,
      'pieces', coalesce((
        select jsonb_agg(jsonb_build_object('name', p.name, 'category', p.category, 'karat', p.karat, 'weight', p.weight,
                 'price', round(p.weight * (g.usd + p.making_usd) * coalesce(v_fx, 1)),
                 'photo', l.shop_id || '/' || p.photo_path) order by x.n)
          from unnest(l.pieces) with ordinality x(id, n)
          join public.display_pieces p on p.id = x.id and p.shop_id = l.shop_id and p.sale_id is null and p.deleted_at is null
          cross join lateral (select private.shop_syrian_gram(l.shop_id, p.karat, coalesce(v_side, 'usd_sell'), interval '100 years') as usd) g), '[]'::jsonb));
  end if;

  v_ounce := private.world_ounce(interval '10 minutes');
  return jsonb_build_object(
    'kind', l.kind,
    'currency', 'SAR',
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
language sql immutable set search_path = '' as $$ select 200 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
