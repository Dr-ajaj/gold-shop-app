-- v160 «الأساس السعودي»: what a Saudi shop's own server needs so the features
-- of the sample account («حساب العرض») are really saved. Needs v145–v159.
--
-- 1. Payments: sale_payments / debt_payments also accept the Saudi methods
--    (mada, visa, mastercard, amex, tamara, tabby) and SAR / EUR.
--    Everything accepted before stays accepted. price_snapshots also accepts
--    the source 'world' (world gold price).
-- 2. «المعروضات» (display_pieces) → switch 'display_pieces'. Every member
--    reads (the sale window lists them), owner / manager write; staff take a
--    piece off the display only through mark_piece_sold(). A sale that is
--    deleted or returned puts its piece back. Photos: private bucket
--    «pieces», one folder per shop.
-- 3. «المسودات» (sale_drafts) → switch 'sale_drafts'. Staff see and change
--    their own drafts, owner / manager see all. Never part of a total.
-- 4. storage_status / storage_reset know the two tables.
--
-- The calculation is not touched. Safe to run twice. Not applied automatically
-- and not meant for Dar Dahab.

-- ================================================================ 1. payments
do $$
declare t text;
begin
  foreach t in array array['sale_payments', 'debt_payments'] loop
    execute format('alter table public.%I drop constraint if exists %I', t, t||'_method_check');
    execute format('alter table public.%I add constraint %I check (method in (''cash'',''shamcash'',''card'',''mada'',''visa'',''mastercard'',''amex'',''tamara'',''tabby''))', t, t||'_method_check');
    execute format('alter table public.%I drop constraint if exists %I', t, t||'_currency_check');
    execute format('alter table public.%I add constraint %I check (currency in (''USD'',''SYP'',''SAR'',''EUR''))', t, t||'_currency_check');
  end loop;
  alter table public.price_snapshots drop constraint if exists price_snapshots_source_check;
  alter table public.price_snapshots add constraint price_snapshots_source_check check (source in ('sp_today', 'telegram', 'manual', 'world'));
end $$;

-- ================================================================ 2. pieces
insert into public.features (key, title_ar, released, full_plan, sort) values
  ('display_pieces', 'المعروضات', true, true, 90),
  ('sale_drafts', 'المسودات', true, true, 100)
on conflict (key) do nothing;

create table if not exists public.display_pieces (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  number integer not null default 0 check (number >= 0),   -- label number, unique in the shop
  name text not null,
  category text not null,
  karat integer not null check (karat between 1 and 24),
  weight numeric not null check (weight > 0),               -- grams
  making_usd numeric not null default 0 check (making_usd >= 0),  -- USD per gram
  photo_path text,                                          -- in bucket «pieces», without the shop folder
  sale_id uuid,                                             -- the sale that took it; null = on display
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz,
  foreign key (sale_id, shop_id) references public.sales (id, shop_id) on delete set null (sale_id)
);
create unique index if not exists display_pieces_number_idx on public.display_pieces (shop_id, number);
create index if not exists display_pieces_sale_idx on public.display_pieces (sale_id, shop_id);

-- Two devices offline can pick the same label number: the later one gets the
-- next free number instead of being refused.
create or replace function private.piece_number() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('piece_number:' || new.shop_id::text, 0));
  -- an upsert of a row that is already here keeps its number
  if exists (select 1 from public.display_pieces p where p.id = new.id) then return new; end if;
  if new.number < 1 or exists (select 1 from public.display_pieces p where p.shop_id = new.shop_id and p.number = new.number) then
    select greatest(coalesce(max(p.number), 1000), 1000) + 1 into new.number
    from public.display_pieces p where p.shop_id = new.shop_id;
  end if;
  return new;
end $$;
drop trigger if exists display_pieces_number on public.display_pieces;
create trigger display_pieces_number before insert on public.display_pieces
  for each row execute function private.piece_number();

-- The label number and the sale link are the server's: an edit sent from an
-- older copy of the piece never changes them (mark_piece_sold does).
create or replace function private.guard_piece() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.number := old.number;
  if new.sale_id is distinct from old.sale_id
     and new.sale_id is not null
     and coalesce(current_setting('app.piece_sold', true), '') <> new.id::text then
    new.sale_id := old.sale_id;
  elsif new.sale_id is null and old.sale_id is not null
     and coalesce(current_setting('app.piece_back', true), '') <> old.sale_id::text
     and exists (select 1 from public.sales s where s.id = old.sale_id and s.deleted_at is null and s.returned_at is null) then
    new.sale_id := old.sale_id;
  end if;
  return new;
end $$;
drop trigger if exists display_pieces_guard on public.display_pieces;
create trigger display_pieces_guard before update on public.display_pieces
  for each row execute function private.guard_piece();

-- Takes a piece off the display for a saved sale. Any member who may sell.
create or replace function private.mark_piece_sold(p_piece uuid, p_sale uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v public.display_pieces; v_sale public.sales;
begin
  select * into v from public.display_pieces where id = p_piece for update;
  if v.id is null or not private.has_role(v.shop_id, array['owner', 'manager', 'sales'])
     or not private.feature_open(v.shop_id, 'display_pieces') then
    raise exception 'piece not available' using errcode = '42501';
  end if;
  select * into v_sale from public.sales s where s.id = p_sale and s.shop_id = v.shop_id;
  if v_sale.id is null or (v_sale.created_by is distinct from (select auth.uid())
       and not private.has_role(v.shop_id, array['owner', 'manager'])) then
    raise exception 'sale not found' using errcode = '42501';
  end if;
  if v.sale_id = p_sale then return; end if;  -- sent twice
  if v.sale_id is not null and exists (select 1 from public.sales s where s.id = v.sale_id and s.deleted_at is null and s.returned_at is null) then
    raise exception 'piece already sold' using errcode = '23505';
  end if;
  if v_sale.deleted_at is not null or v_sale.returned_at is not null then return; end if;  -- undone before it was sent
  perform set_config('app.piece_sold', v.id::text, true);
  update public.display_pieces set sale_id = p_sale where id = p_piece;
  perform set_config('app.piece_sold', '', true);
end $$;
create or replace function public.mark_piece_sold(p_piece uuid, p_sale uuid) returns void
language sql security invoker set search_path = '' as $$ select private.mark_piece_sold(p_piece, p_sale); $$;
revoke execute on function private.piece_number(), private.guard_piece() from public, anon, authenticated;
revoke execute on function private.mark_piece_sold(uuid, uuid), public.mark_piece_sold(uuid, uuid) from public, anon;
grant execute on function private.mark_piece_sold(uuid, uuid), public.mark_piece_sold(uuid, uuid) to authenticated;

-- Deleted or returned sale → its piece is on display again.
create or replace function private.piece_back() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.deleted_at is not null or new.returned_at is not null) and old.deleted_at is null and old.returned_at is null then
    perform set_config('app.piece_back', new.id::text, true);
    update public.display_pieces set sale_id = null where sale_id = new.id and shop_id = new.shop_id;
    perform set_config('app.piece_back', '', true);
  end if;
  return null;
end $$;
revoke execute on function private.piece_back() from public, anon, authenticated;
drop trigger if exists sales_piece_back on public.sales;
create trigger sales_piece_back after update on public.sales
  for each row execute function private.piece_back();

-- ================================================================ 3. drafts
create table if not exists public.sale_drafts (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  saved_at timestamptz not null default now(),
  data jsonb not null check (jsonb_typeof(data) = 'object' and pg_column_size(data) < 65536),
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz
);
create index if not exists sale_drafts_shop_idx on public.sale_drafts (shop_id);

-- ---------------------------------------------------------------- RLS + triggers
do $$
declare v_open text; v_admin text; v_mine text; t text;
begin
  v_open := 'private.feature_open(shop_id, ''display_pieces'')';
  v_admin := 'private.has_role(shop_id, ''{owner,manager}''::text[]) and ' || v_open;
  alter table public.display_pieces enable row level security;
  drop policy if exists display_pieces_select on public.display_pieces;
  drop policy if exists display_pieces_insert on public.display_pieces;
  drop policy if exists display_pieces_update on public.display_pieces;
  drop policy if exists display_pieces_delete on public.display_pieces;
  execute 'create policy display_pieces_select on public.display_pieces for select to authenticated using (private.is_member(shop_id) and ' || v_open || ')';
  execute 'create policy display_pieces_insert on public.display_pieces for insert to authenticated with check (' || v_admin || ')';
  execute 'create policy display_pieces_update on public.display_pieces for update to authenticated using (' || v_admin || ') with check (' || v_admin || ')';
  execute 'create policy display_pieces_delete on public.display_pieces for delete to authenticated using (' || v_admin || ')';

  v_mine := 'private.feature_open(shop_id, ''sale_drafts'') and (private.has_role(shop_id, ''{owner,manager}''::text[])'
         || ' or (private.has_role(shop_id, ''{sales}''::text[]) and created_by = (select auth.uid())))';
  alter table public.sale_drafts enable row level security;
  drop policy if exists sale_drafts_select on public.sale_drafts;
  drop policy if exists sale_drafts_insert on public.sale_drafts;
  drop policy if exists sale_drafts_update on public.sale_drafts;
  drop policy if exists sale_drafts_delete on public.sale_drafts;
  execute 'create policy sale_drafts_select on public.sale_drafts for select to authenticated using (' || v_mine || ')';
  execute 'create policy sale_drafts_insert on public.sale_drafts for insert to authenticated with check (' || v_mine || ')';
  execute 'create policy sale_drafts_update on public.sale_drafts for update to authenticated using (' || v_mine || ') with check (' || v_mine || ')';
  execute 'create policy sale_drafts_delete on public.sale_drafts for delete to authenticated using (' || v_mine || ')';

  foreach t in array array['display_pieces', 'sale_drafts'] loop
    execute format('revoke all on public.%I from anon', t);
    execute format('drop trigger if exists %I on public.%I', t||'_stamp', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.stamp()', t||'_stamp', t);
    execute format('drop trigger if exists %I on public.%I', t||'_guard_build', t);
    execute format('create trigger %I before insert or update or delete on public.%I for each row execute function private.guard_client_build()', t||'_guard_build', t);
  end loop;
  -- drafts are scribbles: only the pieces go to the change log
  drop trigger if exists display_pieces_log on public.display_pieces;
  create trigger display_pieces_log after insert or update or delete on public.display_pieces
    for each row execute function private.log_activity();
end $$;

-- ---------------------------------------------------------------- photos
-- Objects are named <shop id>/<piece id>/<random>.jpg
create or replace function private.piece_photo_shop(p_name text) returns uuid
language sql immutable set search_path = '' as $$
  select case when split_part(p_name, '/', 1) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
              then split_part(p_name, '/', 1)::uuid end;
$$;
grant execute on function private.piece_photo_shop(text) to authenticated;

do $$
declare v_read text; v_write text;
begin
  if to_regclass('storage.buckets') is null then
    raise notice 'no storage schema: photos skipped';
    return;
  end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('pieces', 'pieces', false, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;
  v_read := 'bucket_id = ''pieces'' and private.is_member(private.piece_photo_shop(name)) and private.feature_open(private.piece_photo_shop(name), ''display_pieces'')';
  v_write := 'bucket_id = ''pieces'' and private.has_role(private.piece_photo_shop(name), ''{owner,manager}''::text[]) and private.feature_open(private.piece_photo_shop(name), ''display_pieces'')';
  drop policy if exists pieces_photo_select on storage.objects;
  drop policy if exists pieces_photo_insert on storage.objects;
  drop policy if exists pieces_photo_update on storage.objects;
  drop policy if exists pieces_photo_delete on storage.objects;
  execute 'create policy pieces_photo_select on storage.objects for select to authenticated using (' || v_read || ')';
  execute 'create policy pieces_photo_insert on storage.objects for insert to authenticated with check (' || v_write || ')';
  execute 'create policy pieces_photo_update on storage.objects for update to authenticated using (' || v_write || ') with check (' || v_write || ')';
  execute 'create policy pieces_photo_delete on storage.objects for delete to authenticated using (' || v_write || ')';
end $$;

-- ================================================================ 4. storage
-- Same functions as v147 / v158, plus the two new tables. The photo files are
-- removed by the app (Supabase refuses deleting storage rows from SQL).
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
                       'scrap_purchases','workshops','workshop_moves','shop_orders','display_pieces','sale_drafts');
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
