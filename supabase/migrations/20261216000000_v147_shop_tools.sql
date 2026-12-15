-- v147 «أدوات المحل» + «شو الجديد» (REFERENCE §26). Needs v145 and v146 first.
--
-- 1. The tables of the new shop tools, exactly as the app (1.3.19) writes and
--    reads them: one row per record, upsert by id, soft delete via deleted_at.
--    * scrap_purchases (الكسر)           → switch 'scrap'
--    * workshops, workshop_moves (الورشة) → switch 'workshop'
--    * shop_orders (التفصيل / التصليح)    → 'custom_orders' when kind = 'custom',
--                                           'repairs' when kind = 'repair'
--    Read and write: the shop's owner / manager only, and only while that
--    tool is open for the shop (private.feature_open, v145). A closed tool
--    hides its rows and refuses writes (the data stays on the server).
--    Same stamp / activity log / minimum-build triggers as the other data
--    tables. Nothing here takes part in the calculation.
--    storage_status / storage_reset (v141) count and reset these tables too.
-- 2. «شو الجديد»: a short video per app update. The developer turns it on or
--    off per update (whats_new.show) and per shop (shop_whats_new, 'on' /
--    'off'; no row = follow the update's switch). The app reads
--    my_whats_new(); the hub uses admin_whats_new, admin_upsert_whats_new,
--    admin_set_whats_new_show, admin_set_shop_whats_new.
--    Seeded: 1.3.19 (build 33), switched OFF, video_url null (null = the app
--    uses its default address).
--
-- features.released is NOT touched: every tool stays closed until the
-- developer releases it after the app ships. Nothing existing is deleted or
-- rewritten (only storage_status / storage_reset get the new tables added).
-- 3. Fix: the blanket «grant execute on all functions in schema private» of
--    v142 / v143 / v145 re-opened private.signup_candidate_email (v132 made it
--    internal). It is closed again here; only security-definer RPCs use it.
-- 4. «ربط الإشعارات» from the hub: admin_connect_hub_push(url, secret, shop)
--    (developer only) creates or updates the three Vault secrets that
--    v143 / v144 read (hub_push_url, hub_push_secret, hub_push_shop). The
--    secret is never returned, logged or stored outside the Vault.
-- Safe to run twice. Not applied automatically.

-- ================================================================ 1. tools
create table if not exists public.scrap_purchases (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  date date not null default current_date,
  karat integer not null check (karat between 1 and 24),
  gold_price numeric not null default 0 check (gold_price >= 0),     -- USD per gram
  discount_mode text not null default 'gram' check (discount_mode in ('gram', 'pct')),
  discount numeric not null default 0 check (discount >= 0),         -- USD per gram or %
  price numeric not null default 0 check (price >= 0),               -- USD per gram paid
  weight numeric not null default 0 check (weight >= 0),             -- grams
  total numeric not null default 0 check (total >= 0),               -- USD
  note text,
  customer_id uuid,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz
);
create index if not exists scrap_purchases_shop_date_idx on public.scrap_purchases (shop_id, date) where deleted_at is null;

create table if not exists public.workshops (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name text not null,
  number text,
  phone text,
  note text,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz
);
create index if not exists workshops_shop_idx on public.workshops (shop_id);

create table if not exists public.workshop_moves (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  workshop_id uuid not null,
  date date not null default current_date,
  kind text not null check (kind in ('out', 'in', 'pay')),
  karat integer check (karat is null or karat between 1 and 24),
  weight numeric not null default 0,   -- grams
  loss numeric not null default 0,     -- grams (هالك)
  wage numeric not null default 0,     -- USD owed
  amount numeric not null default 0,   -- USD paid
  note text,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz
);
create index if not exists workshop_moves_shop_idx on public.workshop_moves (shop_id);
create index if not exists workshop_moves_workshop_idx on public.workshop_moves (workshop_id, shop_id);

create table if not exists public.shop_orders (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  kind text not null check (kind in ('custom', 'repair')),
  date date not null default current_date,
  title text not null,
  customer_id uuid,
  karat integer check (karat is null or karat between 1 and 24),
  weight numeric not null default 0 check (weight >= 0),
  problem text,
  deposit numeric not null default 0 check (deposit >= 0),
  price numeric not null default 0 check (price >= 0),
  due_date date,
  status text not null default 'new' check (status in ('new', 'workshop', 'ready', 'delivered')),
  workshop_id uuid,
  note text,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  deleted_at timestamptz
);
create index if not exists shop_orders_shop_kind_idx on public.shop_orders (shop_id, kind);

-- RLS: owner / manager, and the tool open for that shop.
do $$
declare t record; v_ok text;
begin
  for t in select * from (values
    ('scrap_purchases', $k$'scrap'$k$),
    ('workshops',       $k$'workshop'$k$),
    ('workshop_moves',  $k$'workshop'$k$),
    ('shop_orders',     $k$case kind when 'repair' then 'repairs' else 'custom_orders' end$k$)
  ) as v(tbl, key_sql)
  loop
    v_ok := format('private.has_role(shop_id, ''{owner,manager}''::text[]) and private.feature_open(shop_id, %s)', t.key_sql);
    execute format('alter table public.%I enable row level security', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl||'_select', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl||'_insert', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl||'_update', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl||'_delete', t.tbl);
    execute format('create policy %I on public.%I for select to authenticated using (%s)', t.tbl||'_select', t.tbl, v_ok);
    execute format('create policy %I on public.%I for insert to authenticated with check (%s)', t.tbl||'_insert', t.tbl, v_ok);
    execute format('create policy %I on public.%I for update to authenticated using (%s) with check (%s)', t.tbl||'_update', t.tbl, v_ok, v_ok);
    execute format('create policy %I on public.%I for delete to authenticated using (%s)', t.tbl||'_delete', t.tbl, v_ok);
    -- created_by / updated_by / updated_at, activity log, minimum build
    execute format('drop trigger if exists %I on public.%I', t.tbl||'_stamp', t.tbl);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.stamp()', t.tbl||'_stamp', t.tbl);
    execute format('drop trigger if exists %I on public.%I', t.tbl||'_log', t.tbl);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.log_activity()', t.tbl||'_log', t.tbl);
    execute format('drop trigger if exists %I on public.%I', t.tbl||'_guard_build', t.tbl);
    execute format('create trigger %I before insert or update or delete on public.%I for each row execute function private.guard_client_build()', t.tbl||'_guard_build', t.tbl);
  end loop;
end $$;

-- storage (v141): same functions, the four tool tables added to the data size
-- and to the full reset. Nothing else in them changes.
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
                       'scrap_purchases','workshops','workshop_moves','shop_orders');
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
  delete from public.activity_log   where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_reset', jsonb_build_object('rows', n));
  return jsonb_build_object('total', n);
end $$;

-- ================================================================ 2. شو الجديد
create table if not exists public.whats_new (
  version text primary key,
  build integer not null,
  title_ar text not null,
  video_url text,
  show boolean not null default false,
  audience text not null default 'admins' check (audience in ('all', 'admins')),
  updated_at timestamptz not null default now()
);
alter table public.whats_new enable row level security;
revoke all on public.whats_new from anon, authenticated;

create table if not exists public.shop_whats_new (
  shop_id uuid not null references public.shops(id) on delete cascade,
  version text not null references public.whats_new(version) on delete cascade,
  state text not null check (state in ('on', 'off')),
  updated_at timestamptz not null default now(),
  updated_by text,
  primary key (shop_id, version)
);
alter table public.shop_whats_new enable row level security;
revoke all on public.shop_whats_new from anon, authenticated;

insert into public.whats_new (version, build, title_ar, video_url, show) values
  ('1.3.19', 33, 'أدوات جديدة: الكسر والورشة والتفصيل والتصليح وتنبيه السعر', null, false)
on conflict (version) do nothing;

-- ---------- app ----------
-- Videos to offer in the caller's shop, newest build first. Shown when the
-- shop's override says 'on' (or, without one, whats_new.show is true) and the
-- audience fits: 'all', or 'admins' for the shop's owner / manager and the
-- developer.
create or replace function private.my_whats_new()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid; v_admin boolean;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  v_shop := private.caller_shop();
  v_admin := private.is_developer() or (v_shop is not null and private.has_role(v_shop, array['owner', 'manager']));
  return jsonb_build_object('items', coalesce((
    select jsonb_agg(jsonb_build_object('version', w.version, 'build', w.build, 'title_ar', w.title_ar,
                                        'video_url', w.video_url) order by w.build desc, w.version desc)
    from public.whats_new w
    left join public.shop_whats_new o on o.shop_id = v_shop and o.version = w.version
    where v_shop is not null
      and coalesce(o.state = 'on', w.show)
      and (w.audience = 'all' or v_admin)), '[]'::jsonb));
end $$;

-- ---------- developer (hub) ----------
create or replace function private.admin_whats_new(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return jsonb_build_object('shop_id', p_shop, 'items', coalesce((
    select jsonb_agg(jsonb_build_object(
        'version', w.version, 'build', w.build, 'title_ar', w.title_ar, 'video_url', w.video_url,
        'show', w.show, 'audience', w.audience, 'updated_at', w.updated_at,
        'state', coalesce(o.state, 'auto'), 'shop_updated_at', o.updated_at, 'shop_updated_by', o.updated_by,
        'effective', coalesce(o.state = 'on', w.show)) order by w.build desc, w.version desc)
    from public.whats_new w
    left join public.shop_whats_new o on o.shop_id = p_shop and o.version = w.version), '[]'::jsonb));
end $$;

-- Adds an update or edits its text / video / audience. `show` is never
-- changed here: a new update starts OFF (admin_set_whats_new_show turns it on).
-- p_video_url null or empty = the app's default address.
create or replace function private.admin_upsert_whats_new(p_version text, p_build integer, p_title_ar text,
  p_video_url text default null, p_audience text default 'admins')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_url text := nullif(trim(p_video_url), ''); r jsonb;
begin
  perform private.require_developer();
  if p_version is null or p_version !~ '^[0-9]+(\.[0-9]+){1,3}$' then
    raise exception 'bad version' using errcode = '22023'; end if;
  if p_build is null or p_build < 0 then raise exception 'bad build' using errcode = '22023'; end if;
  if nullif(trim(p_title_ar), '') is null then raise exception 'bad title' using errcode = '22023'; end if;
  if coalesce(p_audience, '') not in ('all', 'admins') then raise exception 'bad audience' using errcode = '22023'; end if;
  if v_url is not null and v_url !~ '^https://' then raise exception 'bad video url' using errcode = '22023'; end if;
  insert into public.whats_new (version, build, title_ar, video_url, audience, updated_at)
  values (p_version, p_build, trim(p_title_ar), v_url, p_audience, now())
  on conflict (version) do update set build = excluded.build, title_ar = excluded.title_ar,
    video_url = excluded.video_url, audience = excluded.audience, updated_at = now()
  returning to_jsonb(whats_new.*) into r;
  return r;
end $$;

create or replace function private.admin_set_whats_new_show(p_version text, p_show boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r jsonb;
begin
  perform private.require_developer();
  if p_show is null then raise exception 'bad value' using errcode = '22023'; end if;
  update public.whats_new set show = p_show, updated_at = now() where version = p_version
  returning to_jsonb(whats_new.*) into r;
  if r is null then raise exception 'unknown version' using errcode = '22023'; end if;
  return r;
end $$;

-- p_state: 'auto' (remove the override), 'on' or 'off'.
create or replace function private.admin_set_shop_whats_new(p_shop uuid, p_version text, p_state text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  if not exists (select 1 from public.shops s where s.id = p_shop) then
    raise exception 'unknown shop' using errcode = '22023'; end if;
  if not exists (select 1 from public.whats_new w where w.version = p_version) then
    raise exception 'unknown version' using errcode = '22023'; end if;
  if p_state = 'auto' then
    delete from public.shop_whats_new where shop_id = p_shop and version = p_version;
  elsif p_state in ('on', 'off') then
    insert into public.shop_whats_new (shop_id, version, state, updated_at, updated_by)
    values (p_shop, p_version, p_state, now(), (select auth.jwt() ->> 'email'))
    on conflict (shop_id, version) do update set state = excluded.state,
      updated_at = now(), updated_by = excluded.updated_by;
  else
    raise exception 'bad state' using errcode = '22023';
  end if;
  return private.admin_whats_new(p_shop);
end $$;

-- ---------- grants + public wrappers (security invoker) ----------
revoke execute on function private.storage_status(uuid), private.storage_reset(uuid, text),
  private.my_whats_new(), private.admin_whats_new(uuid),
  private.admin_upsert_whats_new(text, integer, text, text, text),
  private.admin_set_whats_new_show(text, boolean),
  private.admin_set_shop_whats_new(uuid, text, text) from public, anon;
grant execute on function private.storage_status(uuid), private.storage_reset(uuid, text),
  private.my_whats_new(), private.admin_whats_new(uuid),
  private.admin_upsert_whats_new(text, integer, text, text, text),
  private.admin_set_whats_new_show(text, boolean),
  private.admin_set_shop_whats_new(uuid, text, text) to authenticated;

create or replace function public.my_whats_new() returns jsonb
language sql security invoker set search_path = '' as $$ select private.my_whats_new(); $$;
create or replace function public.admin_whats_new(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_whats_new(p_shop); $$;
create or replace function public.admin_upsert_whats_new(p_version text, p_build integer, p_title_ar text,
  p_video_url text default null, p_audience text default 'admins') returns jsonb
language sql security invoker set search_path = '' as $$
  select private.admin_upsert_whats_new(p_version, p_build, p_title_ar, p_video_url, p_audience); $$;
create or replace function public.admin_set_whats_new_show(p_version text, p_show boolean) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_whats_new_show(p_version, p_show); $$;
create or replace function public.admin_set_shop_whats_new(p_shop uuid, p_version text, p_state text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_set_shop_whats_new(p_shop, p_version, p_state); $$;

do $$
declare f text;
begin
  foreach f in array array[
    'my_whats_new()', 'admin_whats_new(uuid)', 'admin_upsert_whats_new(text,integer,text,text,text)',
    'admin_set_whats_new_show(text,boolean)', 'admin_set_shop_whats_new(uuid,text,text)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ================================================================ 3. fix
-- v132's internal helper, re-opened by the blanket grants of v142 / v143 / v145.
revoke execute on function private.signup_candidate_email(uuid, uuid) from public, anon, authenticated;

-- ================================================================ 4. hub push
create or replace function private.admin_connect_hub_push(p_url text, p_secret text, p_shop text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_name text; v_value text;
begin
  perform private.require_developer();  -- same check as admin_push_tokens (v143)
  if p_url is null or p_url !~ '^https://[a-z0-9.-]+/functions/v1/push$' then
    raise exception 'bad url' using errcode = '22023';
  end if;
  if p_secret is null or length(p_secret) not between 32 and 256 then
    raise exception 'bad secret' using errcode = '22023';
  end if;
  if p_shop is null or p_shop !~ '^[a-z][a-z0-9_]{2,30}$' then
    raise exception 'bad shop' using errcode = '22023';
  end if;
  foreach v_name in array array['hub_push_url', 'hub_push_secret', 'hub_push_shop'] loop
    v_value := case v_name when 'hub_push_url' then p_url
                           when 'hub_push_secret' then p_secret
                           else p_shop end;
    select s.id into v_id from vault.secrets s where s.name = v_name;
    if v_id is null then
      perform vault.create_secret(v_value, v_name, 'hub push (set by the hub)');
    else
      perform vault.update_secret(v_id, v_value);
    end if;
    v_id := null;
  end loop;
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function private.admin_connect_hub_push(text, text, text) from public, anon;
grant execute on function private.admin_connect_hub_push(text, text, text) to authenticated;

create or replace function public.admin_connect_hub_push(p_url text, p_secret text, p_shop text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_connect_hub_push(p_url, p_secret, p_shop); $$;
revoke execute on function public.admin_connect_hub_push(text, text, text) from public, anon;
grant execute on function public.admin_connect_hub_push(text, text, text) to authenticated;
