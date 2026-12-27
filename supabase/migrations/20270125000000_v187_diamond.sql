-- v187 «الباقة الماسية»: ميزان الثروة، الدرع الذهبي، القطع الراكدة، كبار العملاء، تنبيه السعر،
-- المعرض الحي، الألبوم الخاص، بوصلة المواسم؛ وشاشة الأسعار لكل الباقات؛ ومعها ملصقات القطع ورمز QR (الاحترافية والأساسية).
--
-- 1. Switches, closed for every shop until its package, or the developer, opens
--    them from the hub (not part of the older full plan). The first three only
--    read what the owner already reads, so the app is what locks them.
-- 2. customer_occasions (a customer's yearly days) and price_targets (gold
--    prices waited for): the owner alone, while their switch is open.
-- 3. Every 10 minutes, and only while a price is waited for, the world gold
--    price is read; a target that is reached gets hit_at and the owner's
--    phones are told, once.
-- 4. show_links: the shop's screen, the private albums and the price screen. Whoever has a link
--    reads show_page(token) without an account: name, karat, weight, price now
--    and photo of the chosen pieces still on display (or the gold prices alone),
--    nothing else. A closed
--    switch or a deleted link shows nothing.
-- 5. The storage and restore functions know the three tables.
--
-- A tool's name is its features.title_ar: change it there and the message
-- follows. No calculation is touched. Deletes nothing. Safe to run twice. Not
-- applied automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('wealth', 'ميزان الثروة', true, false, false, 120),
  ('shield', 'الدرع الذهبي', true, false, false, 121),
  ('expert_eye', 'القطع الراكدة', true, false, false, 122),
  ('opportunity', 'تنبيه السعر', true, false, false, 123),
  ('vip', 'كبار العملاء', true, false, false, 124),
  ('showcase', 'المعرض الحي', true, false, false, 125),
  ('album', 'الألبوم الخاص', true, false, false, 126),
  ('stickers', 'طباعة الملصقات', true, false, false, 127),
  ('piece_qr', 'رمز QR للقطعة', true, false, false, 128),
  ('seasons', 'بوصلة المواسم', true, false, false, 129),
  ('price_screen', 'شاشة الأسعار', true, true, false, 130)
on conflict (key) do nothing;

-- ================================================================ 2. tables
create table if not exists public.customer_occasions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  customer_id uuid not null,
  kind text not null check (kind in ('birthday', 'wedding', 'newborn', 'other')),
  month integer not null check (month between 1 and 12),
  day integer not null check (day between 1 and 31),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  foreign key (customer_id, shop_id) references public.customers (id, shop_id) on delete cascade
);
create index if not exists customer_occasions_customer_idx on public.customer_occasions (customer_id, shop_id);
create index if not exists customer_occasions_shop_idx on public.customer_occasions (shop_id);

create table if not exists public.price_targets (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  karat integer not null check (karat between 1 and 24),
  down boolean not null,                       -- true = waits for a fall
  usd numeric not null check (usd > 0),        -- USD per gram
  hit_at timestamptz,                          -- set by the server; null = waiting
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz
);
create index if not exists price_targets_shop_idx on public.price_targets (shop_id);
create index if not exists price_targets_waiting_idx on public.price_targets (shop_id) where hit_at is null;

-- The end of a link is made on the owner's device, so it can be sent at once.
create table if not exists public.show_links (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  kind text not null check (kind in ('tv', 'album', 'prices')),
  token text not null unique check (token ~ '^[2-9A-HJ-NP-Z]{6,16}$'),
  customer_id uuid,                            -- the album's customer
  pieces uuid[] not null default '{}' check (cardinality(pieces) <= 200),  -- in order
  seconds integer not null default 10 check (seconds between 3 and 120),
  dark boolean not null default true,          -- the price screen's colours
  design text not null default '' check (length(design) <= 40), -- and its design; '' = the app's first one
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  foreign key (customer_id, shop_id) references public.customers (id, shop_id) on delete cascade
);
create index if not exists show_links_shop_idx on public.show_links (shop_id);
create index if not exists show_links_customer_idx on public.show_links (customer_id, shop_id);

-- The switch a link lives under.
create or replace function private.show_key(p_kind text) returns text
language sql immutable set search_path = '' as $$
  select case p_kind when 'album' then 'album' when 'prices' then 'price_screen' else 'showcase' end;
$$;
grant execute on function private.show_key(text) to authenticated;

do $$
declare t record; v text;
begin
  for t in select * from (values ('customer_occasions', quote_literal('vip')), ('price_targets', quote_literal('opportunity')),
                                 ('show_links', 'private.show_key(kind)')) x(tbl, key) loop
    v := format('private.has_role(shop_id, ''{owner}''::text[]) and private.feature_open(shop_id, %s)', t.key);
    execute format('alter table public.%I enable row level security', t.tbl);
    execute format('revoke all on public.%I from anon', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_owner', t.tbl);
    execute format('create policy %I on public.%I for all to authenticated using (%s) with check (%s)', t.tbl || '_owner', t.tbl, v, v);
    execute format('drop trigger if exists %I on public.%I', t.tbl || '_stamp', t.tbl);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.stamp()', t.tbl || '_stamp', t.tbl);
    execute format('drop trigger if exists %I on public.%I', t.tbl || '_guard_build', t.tbl);
    execute format('create trigger %I before insert or update or delete on public.%I for each row execute function private.guard_client_build()', t.tbl || '_guard_build', t.tbl);
    perform private.sync_track(t.tbl);
  end loop;
end $$;

-- ================================================================ 3. price check
-- Marks the targets reached at [p_ounce] (USD per ounce of pure gold) and tells
-- their owners. Same gram price as the app (WorldGoldParser.gramUsd).
create or replace function private.price_targets_check(p_ounce numeric) returns integer
language plpgsql security definer set search_path = '' as $$
declare r record; n integer := 0; url text; secret text; shop text; toks jsonb; v_title text;
begin
  -- A broken answer is not a price.
  if p_ounce is null or p_ounce not between 500 and 50000 then return 0; end if;
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  select title_ar into v_title from public.features where key = 'opportunity';
  for r in
    with now_at as (select t.id, round(p_ounce / 31.1034768 * t.karat / 24, 4) as gram from public.price_targets t
                    where t.hit_at is null and private.feature_open(t.shop_id, 'opportunity'))
    update public.price_targets t set hit_at = now() from now_at a
    where a.id = t.id and t.hit_at is null and case when t.down then a.gram <= t.usd else a.gram >= t.usd end
    returning t.shop_id, t.karat, t.down, a.gram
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
          'text', format('%s عيار %s إلى %s ر.س للجرام', case when r.down then 'انخفض' else 'ارتفع' end, r.karat, to_char(r.gram * 3.75, 'FM999990.00')),
          'tokens', toks),
        timeout_milliseconds := 10000);
    exception when others then null; -- a push must never undo the mark
    end;
  end loop;
  return n;
end $$;

-- The last world price read (USD per ounce), one row for the whole server.
create table if not exists private.world_gold (
  one boolean primary key default true check (one),
  ounce numeric,
  at timestamptz,
  asked_at timestamptz
);
insert into private.world_gold default values on conflict do nothing;

-- The world price, read again when older than [p_age]: one reader at a time,
-- once a minute at most. Null when nothing newer than three hours is known.
create or replace function private.world_ounce(p_age interval) returns numeric
language plpgsql security definer set search_path = '' as $$
declare w private.world_gold; r record; v numeric;
begin
  select * into w from private.world_gold;
  if w.at is null or w.at < now() - p_age then
    if (w.asked_at is null or w.asked_at < now() - interval '1 minute') and pg_try_advisory_xact_lock(hashtext('world_gold')) then
      update private.world_gold set asked_at = now();
      begin
        perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '4000');
        select * into r from extensions.http_get('https://xaus.com/api/v1/spot');
        if r.status = 200 then
          v := (r.content::jsonb ->> 'spot_usd_oz')::numeric;
          -- A broken answer is not a price.
          if v between 500 and 50000 then
            update private.world_gold set ounce = v, at = now();
            return v;
          end if;
        end if;
      exception when others then null; -- asked again later
      end;
    end if;
  end if;
  return case when w.at > now() - interval '3 hours' then w.ounce end;
end $$;

create or replace function private.price_targets_run() returns integer
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.price_targets t where t.hit_at is null and private.feature_open(t.shop_id, 'opportunity')) then return 0; end if;
  return private.price_targets_check(private.world_ounce(interval '9 minutes'));
end $$;
revoke execute on function private.world_ounce(interval) from public, anon, authenticated;
revoke execute on function private.price_targets_check(numeric), private.price_targets_run() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'cron') then
    perform cron.schedule('price-targets-10m', '*/10 * * * *', 'select private.price_targets_run()');
  end if;
end $$;

-- ================================================================ 4. links
-- What the holder of a link sees; null = no such link (any more). A piece's
-- price is the app's own: weight × (gram price + making charge), in riyals;
-- the parts of it stay in the shop.
create or replace function public.show_page(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.show_links; v_manual jsonb; v_side text; v_ounce numeric;
begin
  select * into l from public.show_links where token = upper(trim(p_token));
  if not found or not private.feature_open(l.shop_id, private.show_key(l.kind))
     or (l.kind <> 'prices' and not private.feature_open(l.shop_id, 'display_pieces')) then return null; end if;
  select value into v_manual from public.shop_settings where shop_id = l.shop_id and key = 'manual_gold';
  select case when value #>> '{}' = 'buy' then 'usd_buy' else 'usd_sell' end into v_side from public.shop_settings where shop_id = l.shop_id and key = 'price_pick';
  v_ounce := private.world_ounce(interval '10 minutes');
  if l.kind = 'prices' then
    return jsonb_build_object('kind', l.kind, 'dark', l.dark, 'design', l.design, 'shop', (select name_ar from public.shops where id = l.shop_id),
      'at', case when v_manual is null or v_manual = 'null'::jsonb then (select at from private.world_gold) end,
      'gold', (select coalesce(jsonb_object_agg(k, jsonb_build_array(
                 round(coalesce((v_manual -> k::text ->> 'usd_buy')::numeric, w) * 3.75, 2), round(coalesce((v_manual -> k::text ->> 'usd_sell')::numeric, w) * 3.75, 2))), '{}'::jsonb)
                 from unnest(array[24, 22, 21, 18]) k cross join lateral (select round(v_ounce / 31.1034768 * k / 24, 4) as w) g
                where coalesce((v_manual -> k::text ->> 'usd_sell')::numeric, w) is not null));
  end if;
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

-- Whether a photo belongs to a piece some open link shows now.
create or replace function public.show_photo(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.display_pieces p join public.show_links l on l.shop_id = p.shop_id and p.id = any(l.pieces)
     where p.shop_id = private.piece_photo_shop(p_name) and p.shop_id || '/' || p.photo_path = p_name
       and p.sale_id is null and p.deleted_at is null
       and private.feature_open(l.shop_id, private.show_key(l.kind))
       and private.feature_open(l.shop_id, 'display_pieces'));
$$;
revoke all on function public.show_photo(text) from public;
grant execute on function public.show_photo(text) to anon, authenticated;

-- Only a photo asked for by its whole name: the store cannot be listed.
do $$
begin
  if to_regclass('storage.objects') is null or to_regprocedure('storage.operation()') is null then
    raise notice 'no storage schema: photos of links skipped';
    return;
  end if;
  drop policy if exists pieces_photo_show on storage.objects;
  execute 'create policy pieces_photo_show on storage.objects for select to anon, authenticated using (bucket_id = ''pieces'' and storage.operation() like ''%object.get%'' and public.show_photo(name))';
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
                       'scrap_purchases','workshops','workshop_moves','shop_orders','display_pieces','sale_drafts','customer_occasions','price_targets','show_links');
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
  delete from public.show_links     where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.price_targets  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_occasions where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sale_drafts    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.display_pieces where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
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
    'customer_occasions','price_targets','show_links','shop_settings'];
$$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 187 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
