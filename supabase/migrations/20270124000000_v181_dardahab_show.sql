-- دار دهب: «المعرض الحي» و«الألبوم الخاص».
--
-- * روابط الشاشة والألبومات. المالك بس بيعملها وبيعدّلها.
-- * يلي معو الرابط بيشوف بلا حساب: الاسم والعيار والوزن والسعر هلأ (بالدولار)
--   وصورة القطع المختارة يلي لسا معروضة، ولا شي تاني.
-- * إذا انحذف الرابط أو انسكر المفتاح من القاعدة، ما بيطلع شي.
--
-- ما بيمسح شي وما بيقرب على المبيعات ولا الحسابات. آمن يتشغّل مرتين.
-- بدو ملف المعروضات قبله.
begin;

do $$
begin
  if to_regclass('public.display_pieces') is null or to_regprocedure('private.trim_price_history()') is not null
     or not exists (select 1 from public.shops where customer_no = 1) then
    raise exception 'لازم ينلصق ملف المعروضات قبل، على سيرفر دار دهب — ما تغيّر شي';
  end if;
end $$;

do $$
declare v_first boolean := not exists (select 1 from public.features where key = 'showcase');
begin
  insert into public.features (key, title_ar, released, full_plan, sort) values
    ('showcase', 'المعرض الحي', true, true, 125), ('album', 'الألبوم الخاص', true, true, 126)
  on conflict (key) do nothing;
  if v_first then
    insert into public.shop_features (shop_id, feature, state, note, updated_by)
    select s.id, k.key, 'on', 'المعرض والألبوم', 'v181' from public.shops s cross join (values ('showcase'), ('album')) k(key)
    on conflict (shop_id, feature) do nothing;
  end if;
end $$;

-- The end of a link is made on the owner's device, so it can be sent at once.
create table if not exists public.show_links (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  kind text not null check (kind in ('tv', 'album')),
  token text not null unique check (token ~ '^[2-9A-HJ-NP-Z]{6,16}$'),
  customer_id uuid,                              -- the album's customer
  pieces uuid[] not null default '{}' check (cardinality(pieces) <= 200),  -- in order
  seconds integer not null default 10 check (seconds between 3 and 120),
  dark boolean not null default true,
  design text not null default '' check (length(design) <= 40),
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
  select case p_kind when 'album' then 'album' else 'showcase' end;
$$;
grant execute on function private.show_key(text) to authenticated;

alter table public.show_links enable row level security;
revoke all on public.show_links from anon;
grant select, insert, update, delete on public.show_links to authenticated;
drop policy if exists show_links_owner on public.show_links;
create policy show_links_owner on public.show_links for all to authenticated
  using (private.has_role(shop_id, '{owner}'::text[]) and private.feature_open(shop_id, private.show_key(kind)))
  with check (private.has_role(shop_id, '{owner}'::text[]) and private.feature_open(shop_id, private.show_key(kind)));
drop trigger if exists show_links_stamp on public.show_links;
create trigger show_links_stamp before insert or update on public.show_links for each row execute function private.stamp();
drop trigger if exists show_links_guard_build on public.show_links;
create trigger show_links_guard_build before insert or update or delete on public.show_links
  for each row execute function private.guard_client_build();
select private.sync_track('show_links');

-- What the holder of a link sees; null = no such link (any more). A piece's
-- price is the app's own: weight × (gram price + making charge), in dollars.
create or replace function public.show_page(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare l public.show_links; v_manual jsonb; v_side text; v_gold jsonb;
begin
  select * into l from public.show_links where token = upper(trim(p_token));
  if not found or not private.feature_open(l.shop_id, private.show_key(l.kind))
     or not private.feature_open(l.shop_id, 'display_pieces') then return null; end if;
  select value into v_manual from public.shop_settings where shop_id = l.shop_id and key = 'manual_gold';
  if v_manual is null or jsonb_typeof(v_manual) <> 'object' then v_manual := '{}'::jsonb; end if;
  select case when value #>> '{}' = 'buy' then 'usd_buy' else 'usd_sell' end into v_side from public.shop_settings where shop_id = l.shop_id and key = 'price_pick';
  v_side := coalesce(v_side, 'usd_sell');
  select gold into v_gold from public.price_snapshots where shop_id = l.shop_id and gold <> '{}'::jsonb order by taken_at desc limit 1;
  return jsonb_build_object(
    'kind', l.kind,
    'shop', (select name_ar from public.shops where id = l.shop_id),
    'customer', (select name from public.customers where id = l.customer_id and shop_id = l.shop_id),
    'seconds', l.seconds,
    'pieces', coalesce((
      select jsonb_agg(jsonb_build_object('name', p.name, 'category', p.category, 'karat', p.karat, 'weight', p.weight,
               'price', round(p.weight * (g.usd + p.making_usd)),
               'photo', l.shop_id || '/' || p.photo_path) order by x.n)
        from unnest(l.pieces) with ordinality x(id, n)
        join public.display_pieces p on p.id = x.id and p.shop_id = l.shop_id and p.sale_id is null and p.deleted_at is null
        cross join lateral (select nullif(coalesce(
            (v_manual -> p.karat::text ->> v_side)::numeric,
            (v_gold -> p.karat::text ->> v_side)::numeric,
            round((v_gold -> '21' ->> v_side)::numeric * p.karat / 21, 4)), 0) as usd) g), '[]'::jsonb));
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

create or replace function private.storage_reset(p_shop uuid, p_confirm text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n int := 0; k int;
begin
  perform private.require_owner_or_developer(p_shop);
  if p_confirm is distinct from 'RESET' then raise exception 'confirm with RESET' using errcode = '22023'; end if;
  delete from public.price_targets  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_occasions where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.show_links     where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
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
language sql immutable set search_path = '' as $$ select 181 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';

commit;

-- النتيجة: 2.
select count(*) as "مفاتيح المعرض والألبوم" from public.features where key in ('showcase', 'album');
