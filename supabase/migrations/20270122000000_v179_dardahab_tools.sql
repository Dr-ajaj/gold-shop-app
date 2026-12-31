-- دار دهب: «مناسباتك» و«تنبيه السعر» و«ملخص اليوم»، ومفاتيح الأدوات الإضافية بالقاعدة.
--
-- * مناسباتك: جدول مناسبات الزبائن ومناسبات المحل. للمالك بس.
-- * تنبيه السعر: الأسعار المنتظرة (دولار للغرام). كل ما ينحفظ سعر جديد
--   (تلقائي أو يدوي) السيرفر بيقارن، وبيبعت إشعار لموبايل المالك مرة وحدة.
-- * ملخص اليوم: مرة باليوم، بالساعة يلي بيختارها المالك (توقيت دمشق).
-- * مفاتيح: قيمة ذهبك الآن، ذهب التعويض، القطع الراكدة، مبيعات المواسم،
--   مناسباتك، تنبيه السعر، ملخص اليوم. كلهن مفتوحين للمحل، وبينسكروا من القاعدة.
--
-- ما بيمسح شي، وما بيقرب على المبيعات ولا الحسابات. آمن يتشغّل مرتين.
-- بيوقف بلا ما يغيّر شي إذا ما كان سيرفر دار دهب.
begin;

do $$
begin
  if to_regclass('public.features') is null or to_regprocedure('private.sync_track(text,text,text)') is null
     or to_regprocedure('private.trim_price_history()') is not null
     or not exists (select 1 from public.shops where customer_no = 1) then
    raise exception 'هاد مو سيرفر دار دهب — ما تغيّر شي';
  end if;
end $$;

-- ================================================================ 1. switches
do $$
declare v_first boolean := not exists (select 1 from public.features where key = 'opportunity');
begin
  insert into public.features (key, title_ar, released, full_plan, sort) values
    ('wealth', 'قيمة ذهبك الآن', true, true, 120),
    ('shield', 'ذهب التعويض', true, true, 121),
    ('expert_eye', 'القطع الراكدة', true, true, 122),
    ('opportunity', 'تنبيه السعر', true, true, 123),
    ('vip', 'مناسباتك', true, true, 124),
    ('seasons', 'مبيعات المواسم', true, true, 129),
    ('day_summary', 'ملخص اليوم', true, true, 123)
  on conflict (key) do nothing;
  if v_first then
    insert into public.shop_features (shop_id, feature, state, note, updated_by)
    select s.id, k.key, 'on', 'الأدوات الإضافية', 'v179'
      from public.shops s
     cross join (values ('wealth'), ('shield'), ('expert_eye'), ('opportunity'), ('vip'), ('seasons'), ('day_summary')) k(key)
    on conflict (shop_id, feature) do nothing;
  end if;
end $$;

-- ================================================================ 2. tables
create table if not exists public.customer_occasions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  customer_id uuid,                              -- empty = an occasion of the shop's own
  name text,
  kind text not null check (kind in ('birthday', 'wedding', 'newborn', 'other')),
  month integer not null check (month between 1 and 12),
  day integer not null check (day between 1 and 31),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  foreign key (customer_id, shop_id) references public.customers (id, shop_id) on delete cascade,
  constraint customer_occasions_whose check (
    (customer_id is not null and name is null)
    or (customer_id is null and name is not null and length(btrim(name)) between 1 and 60))
);
create index if not exists customer_occasions_customer_idx on public.customer_occasions (customer_id, shop_id);
create index if not exists customer_occasions_shop_idx on public.customer_occasions (shop_id);

create table if not exists public.price_targets (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  karat integer not null check (karat between 1 and 24),
  down boolean not null,                         -- true = waits for a fall
  usd numeric not null check (usd > 0),          -- USD per gram
  hit_at timestamptz,                            -- set by the server; empty = waiting
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz
);
create index if not exists price_targets_shop_idx on public.price_targets (shop_id);

do $$
declare t record; v text;
begin
  for t in select * from (values ('customer_occasions', 'vip'), ('price_targets', 'opportunity')) x(tbl, key) loop
    v := format('private.has_role(shop_id, ''{owner}''::text[]) and private.feature_open(shop_id, %L)', t.key);
    execute format('alter table public.%I enable row level security', t.tbl);
    execute format('revoke all on public.%I from anon', t.tbl);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_owner', t.tbl);
    execute format('create policy %I on public.%I for all to authenticated using (%s) with check (%s)', t.tbl || '_owner', t.tbl, v, v);
    execute format('drop trigger if exists %I on public.%I', t.tbl || '_stamp', t.tbl);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.stamp()', t.tbl || '_stamp', t.tbl);
    execute format('drop trigger if exists %I on public.%I', t.tbl || '_guard_build', t.tbl);
    execute format('create trigger %I before insert or update or delete on public.%I for each row execute function private.guard_client_build()', t.tbl || '_guard_build', t.tbl);
    perform private.sync_track(t.tbl);
  end loop;
end $$;

-- ================================================================ 3. price targets
-- Marks the targets of [p_shop] reached by [p_gold] (the shape of
-- price_snapshots.gold) and tells the owner. A price typed by hand wins, as in
-- the app.
create or replace function private.price_targets_check(p_shop uuid, p_gold jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare r record; n integer := 0; url text; secret text; shop text; toks jsonb; v_manual jsonb;
begin
  if not private.feature_open(p_shop, 'opportunity')
     or not exists (select 1 from public.price_targets t where t.shop_id = p_shop and t.hit_at is null) then
    return 0;
  end if;
  select value into v_manual from public.shop_settings where shop_id = p_shop and key = 'manual_gold';
  if v_manual is null or jsonb_typeof(v_manual) <> 'object' then v_manual := '{}'::jsonb; end if;
  for r in
    with now_at as (
      select t.id, coalesce(
               (v_manual -> t.karat::text ->> 'usd_sell')::numeric,
               (p_gold -> t.karat::text ->> 'usd_sell')::numeric,
               round((p_gold -> '21' ->> 'usd_sell')::numeric * t.karat / 21, 4)) as gram
        from public.price_targets t where t.shop_id = p_shop and t.hit_at is null)
    update public.price_targets t set hit_at = now() from now_at a
     where a.id = t.id and t.hit_at is null and a.gram > 0
       and case when t.down then a.gram <= t.usd else a.gram >= t.usd end
    returning t.karat, t.down, a.gram
  loop
    n := n + 1;
    begin
      select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
      select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
      select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
      select jsonb_agg(p.token) into toks from public.push_tokens p join public.members m on m.user_id = p.user_id and m.shop_id = p.shop_id
       where p.shop_id = p_shop and m.role = 'owner' and m.active and not m.blocked_by_developer;
      continue when url is null or secret is null or shop is null or toks is null;
      perform net.http_post(
        url := url,
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
        body := jsonb_build_object('shop', shop, 'kind', 'notify', 'to', 'shop', 'title', 'تنبيه السعر',
          'text', format('%s عيار %s إلى %s $ للغرام', case when r.down then 'انخفض' else 'ارتفع' end, r.karat, to_char(r.gram, 'FM999990.00')),
          'tokens', toks),
        timeout_milliseconds := 10000);
    exception when others then null; -- a push must never undo the mark
    end;
  end loop;
  return n;
end $$;

-- A new price row, or a price typed by hand. Trouble here never stops the price
-- from being saved.
create or replace function private.after_price_for_targets() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_gold jsonb;
begin
  begin
    if tg_table_name = 'price_snapshots' then
      if new.gold <> '{}'::jsonb then perform private.price_targets_check(new.shop_id, new.gold); end if;
    elsif new.key = 'manual_gold' then
      select gold into v_gold from public.price_snapshots where shop_id = new.shop_id and gold <> '{}'::jsonb order by taken_at desc limit 1;
      perform private.price_targets_check(new.shop_id, coalesce(v_gold, '{}'::jsonb));
    end if;
  exception when others then
    raise warning 'price targets skipped: %', sqlerrm;
  end;
  return null;
end $$;
revoke execute on function private.price_targets_check(uuid, jsonb), private.after_price_for_targets() from public, anon, authenticated;

-- Named to run before the cleanup of old prices (zz_keep_latest).
drop trigger if exists price_targets_new_price on public.price_snapshots;
create trigger price_targets_new_price after insert on public.price_snapshots
  for each row execute function private.after_price_for_targets();
drop trigger if exists price_targets_manual_price on public.shop_settings;
create trigger price_targets_manual_price after insert or update on public.shop_settings
  for each row execute function private.after_price_for_targets();

-- ================================================================ 4. day summary
create table if not exists public.day_summary (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  enabled boolean not null default true,
  hour int not null default 22 check (hour between 0 and 23),
  last_day date,
  updated_at timestamptz not null default now()
);
alter table public.day_summary enable row level security;
revoke all on public.day_summary from anon, authenticated;

create or replace function private.day_summary_owner(p_shop uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.members m where m.shop_id = p_shop and m.user_id = (select auth.uid())
                   and m.role = 'owner' and m.active and not m.blocked_by_developer) then
    raise exception 'owner only' using errcode = '42501';
  end if;
end $$;

create or replace function private.day_summary_get(p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r public.day_summary;
begin
  perform private.day_summary_owner(p_shop);
  select * into r from public.day_summary where shop_id = p_shop;
  return jsonb_build_object('enabled', coalesce(r.enabled, true), 'hour', coalesce(r.hour, 22));
end $$;

create or replace function private.day_summary_set(p_shop uuid, p_enabled boolean, p_hour int) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform private.day_summary_owner(p_shop);
  if p_enabled is null or p_hour is null or p_hour < 0 or p_hour > 23 then
    raise exception 'bad value' using errcode = '22023';
  end if;
  insert into public.day_summary (shop_id, enabled, hour) values (p_shop, p_enabled, p_hour)
  on conflict (shop_id) do update set enabled = excluded.enabled, hour = excluded.hour, updated_at = now();
  return private.day_summary_get(p_shop);
end $$;

-- The words of one day, in dollars. It only adds up what is stored.
create or replace function private.day_summary_text(p_shop uuid, p_day date) returns text
language plpgsql stable security definer set search_path = '' as $$
declare n int; w numeric; usd numeric; diff numeric; other boolean; t text; c public.cash_closes;
begin
  select count(*), coalesce(sum(s.weight), 0), coalesce(sum(s.received_usd), 0) into n, w, usd
    from public.sales s
   where s.shop_id = p_shop and s.date = p_day and s.deleted_at is null and s.returned_at is null;
  t := case when n = 0 then 'لا توجد مبيعات اليوم'
       else 'المبيعات: ' || n || ' · الوزن: ' || to_char(w, 'FM999999990.00') || ' غ'
            || ' · المستلم: ' || to_char(usd, 'FM999999990.00') || ' $' end;
  select * into c from public.cash_closes where shop_id = p_shop and date = p_day order by created_at desc limit 1;
  if c.id is null then return t || E'\n' || 'الصندوق: لم يُغلق اليوم'; end if;
  -- Dollar drawers are added up; a lira drawer only says that it differs.
  select coalesce(sum((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)) filter (where k not like '%syp%'), 0),
         coalesce(bool_or(k like '%syp%' and abs((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)) >= 1), false)
    into diff, other
    from jsonb_object_keys(c.counted) k;
  return t || E'\n' || 'الصندوق: ' || case
    when diff <= -0.01 then 'ناقص ' || to_char(-diff, 'FM999999990.00') || ' $'
    when diff >= 0.01 then 'زائد ' || to_char(diff, 'FM999999990.00') || ' $'
    when other then 'يوجد فرق بالليرة'
    else 'مطابق' end;
end $$;

-- Every hour: the shops whose hour it is now and that were not told today.
create or replace function private.send_day_summaries(p_now timestamptz default now()) returns int
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb; r record; sent int := 0;
  local_now timestamp := p_now at time zone 'Asia/Damascus';
  today date := (p_now at time zone 'Asia/Damascus')::date;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return 0; end if;
  for r in
    select s.id from public.shops s left join public.day_summary d on d.shop_id = s.id
     where coalesce(d.enabled, true) and coalesce(d.hour, 22) = extract(hour from local_now)::int
       and d.last_day is distinct from today and private.feature_open(s.id, 'day_summary')
  loop
    begin
      select jsonb_agg(t.token) into toks from public.push_tokens t
        join public.members m on m.user_id = t.user_id and m.shop_id = t.shop_id
       where t.shop_id = r.id and m.role = 'owner' and m.active and not m.blocked_by_developer;
      continue when toks is null;
      insert into public.day_summary (shop_id, last_day) values (r.id, today)
      on conflict (shop_id) do update set last_day = excluded.last_day;
      perform net.http_post(
        url := url,
        headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
        body := jsonb_build_object('shop', shop, 'kind', 'notify', 'to', 'shop', 'title', 'ملخص اليوم',
          'text', left(private.day_summary_text(r.id, today), 180), 'tokens', toks),
        timeout_milliseconds := 10000);
      sent := sent + 1;
    exception when others then
      null; -- one shop's trouble never stops the others
    end;
  end loop;
  return sent;
end $$;

create or replace function public.day_summary_get(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.day_summary_get(p_shop); $$;
create or replace function public.day_summary_set(p_shop uuid, p_enabled boolean, p_hour int) returns jsonb
language sql security invoker set search_path = '' as $$ select private.day_summary_set(p_shop, p_enabled, p_hour); $$;

revoke execute on function private.day_summary_owner(uuid), private.day_summary_text(uuid, date),
  private.send_day_summaries(timestamptz) from public, anon, authenticated;
revoke execute on function private.day_summary_get(uuid), private.day_summary_set(uuid, boolean, int) from public, anon;
grant execute on function private.day_summary_get(uuid), private.day_summary_set(uuid, boolean, int) to authenticated;
revoke execute on function public.day_summary_get(uuid), public.day_summary_set(uuid, boolean, int) from public, anon;
grant execute on function public.day_summary_get(uuid), public.day_summary_set(uuid, boolean, int) to authenticated;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('day-summary-hourly', '0 * * * *', 'select private.send_day_summaries()');
  end if;
end $$;

-- ================================================================ 5. storage and restore
create or replace function private.storage_status(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_db bigint := pg_database_size(current_database());
  v_limit bigint := coalesce((select (value #>> '{}')::bigint from public.app_config where key = 'storage_limit_bytes'), 524288000);
  v_over numeric := coalesce((select (value #>> '{}')::numeric from public.app_config where key = 'storage_overhead'), 2);
  v_logs bigint; v_data bigint;
begin
  perform private.require_owner_or_developer(p_shop);
  select coalesce(sum(pg_total_relation_size(c.oid)), 0) into v_logs from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where (n.nspname, c.relname) in (('public','price_snapshots'),('public','price_fetch_log'),('public','activity_log'),
          ('public','auth_events'),('public','client_sessions'),('cron','job_run_details'));
  select coalesce(sum(pg_total_relation_size(c.oid)), 0) into v_data from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r'
     and c.relname in ('sales','sale_payments','purchases','customers','customer_debts','debt_payments','expenses','cash_closes','stock_opening',
                       'scrap_purchases','workshops','workshop_moves','shop_orders','customer_occasions','price_targets');
  return jsonb_build_object(
    'db_bytes', v_db,
    'used_bytes', round(v_db * v_over)::bigint,
    'limit_bytes', v_limit,
    'pct', least(100, round(100.0 * v_db * v_over / greatest(v_limit, 1), 1)),
    'logs_bytes', v_logs,
    'data_bytes', v_data,
    'oldest_log_at', (select min(taken_at) from public.price_snapshots where shop_id = p_shop),
    'warn_pct', 80, 'crit_pct', 90);
end $$;

create or replace function private.storage_reset(p_shop uuid, p_confirm text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n int := 0; k int;
begin
  perform private.require_owner_or_developer(p_shop);
  if p_confirm is distinct from 'RESET' then raise exception 'confirm with RESET' using errcode = '22023'; end if;
  delete from public.price_targets  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_occasions where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.debt_payments  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sale_payments  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_debts where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sales          where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.purchases      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.expenses       where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.cash_closes    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.stock_opening  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.scrap_purchases where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.workshop_moves where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.shop_orders    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.workshops      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customers      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.price_snapshots where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  -- the change log is cleared by the developer only
  if private.is_developer() then
    delete from public.activity_log where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  end if;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_reset', jsonb_build_object('rows', n));
  return jsonb_build_object('total', n);
end $$;

create or replace function private.restore_tables() returns text[]
language sql immutable set search_path = '' as $$
  -- parents before children
  select array['customers','customer_debts','sales','sale_payments','debt_payments','purchases','expenses','cash_closes',
    'stock_opening','scrap_purchases','workshops','workshop_moves','shop_orders','display_pieces','sale_drafts',
    'customer_occasions','price_targets','shop_settings'];
$$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 179 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';

commit;

-- النتيجة: 7 مفاتيح.
select count(*) as "مفاتيح الأدوات" from public.features
 where key in ('wealth','shield','expert_eye','opportunity','vip','seasons','day_summary');
