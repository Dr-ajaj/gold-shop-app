-- v172 «قفل مزايا الباقات»: the features and limits of the packages that had no
-- lock yet. Needs v162 (Saudi base) and v169.
--
-- 1. Switches: cashbox and expenses (until now both under settings_tools),
--    customers, zakat, reports, whatsapp, zatca. The last five are open unless
--    the hub closes them (features.always_open). zakat, reports, whatsapp and
--    zatca only compute from what the shop already reads, so the app locks them.
-- 2. Closed = no new writes to expenses / cash_closes / customers /
--    customer_debts / debt_payments. READING STAYS: the drawer's expected
--    amount and what a customer owes are computed from these rows, so hiding
--    them would change numbers. Nothing is deleted; reopening is enough.
-- 3. Limits: workshops (of «الورشة») and karats (of «حدود المحل»). Karats count
--    what is sold or on display; a karat in use stays usable and buying old
--    gold or scrap of any karat is never refused.
-- 4. sync_changes: opening or closing a tool makes devices read everything
--    again; display_pieces and sale_drafts are read by change too.
--
-- Shops that exist when this first runs keep what they have. No row or number
-- = no limit. Safe to run twice. Not applied automatically.

alter table public.features add column if not exists always_open boolean not null default false;

do $$
begin
  if not exists (select 1 from public.features where key = 'cashbox') then
    insert into public.features (key, title_ar, released, full_plan, always_open, sort) values
      ('cashbox',     'الصندوق اليومي',  true, true, false, 71),
      ('expenses',    'المصروفات',       true, true, false, 72),
      ('customers',   'العملاء والديون', true, true, true,  73),
      ('reports',     'التقارير',        true, true, true,  74),
      ('zakat',       'حاسبة الزكاة',    true, true, true,  75),
      ('whatsapp',    'إرسال الفواتير',  true, true, true,  76),
      ('zatca',       'رمز ZATCA',       true, true, true,  77),
      ('shop_limits', 'حدود المحل',      true, true, true,  78);
    -- These two were part of settings_tools: same state as there.
    insert into public.shop_features (shop_id, feature, state, note, updated_by)
    select o.shop_id, k.key, o.state, 'كان ضمن أدوات الإعدادات', 'v172'
    from public.shop_features o cross join (values ('cashbox'), ('expenses')) k(key)
    where o.feature = 'settings_tools'
    on conflict (shop_id, feature) do nothing;
  end if;
end $$;

update public.features set limit_keys = array['workshops'] where key = 'workshop';
update public.features set limit_keys = array['karats'] where key = 'shop_limits';

-- As in v145, plus always_open.
create or replace function private.feature_open(p_shop uuid, p_key text)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((
    select case
      when not f.released then false
      when o.state is not null then o.state = 'on'
      else f.always_open or (f.full_plan and private.plan_is_full(p_shop))
    end
    from public.features f
    left join public.shop_features o on o.shop_id = p_shop and o.feature = f.key
    where f.key = p_key), false);
$$;

-- ---------------------------------------------------------------- writes
do $$
declare t record;
begin
  for t in select * from (values
    ('expenses', 'expenses'), ('cash_closes', 'cashbox'),
    ('customers', 'customers'), ('customer_debts', 'customers'), ('debt_payments', 'customers')
  ) v(tbl, key)
  loop
    execute format('drop policy if exists %I on public.%I', t.tbl || '_tool_insert', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_tool_update', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_tool_delete', t.tbl);
    execute format('create policy %I on public.%I as restrictive for insert to authenticated with check (private.feature_open(shop_id, %L))', t.tbl || '_tool_insert', t.tbl, t.key);
    execute format('create policy %I on public.%I as restrictive for update to authenticated using (private.feature_open(shop_id, %L)) with check (private.feature_open(shop_id, %L))', t.tbl || '_tool_update', t.tbl, t.key, t.key);
    execute format('create policy %I on public.%I as restrictive for delete to authenticated using (private.feature_open(shop_id, %L))', t.tbl || '_tool_delete', t.tbl, t.key);
  end loop;
end $$;

-- ---------------------------------------------------------------- limits
create or replace function private.guard_workshop_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max integer := private.feature_limit(new.shop_id, 'workshop', 'workshops'); v_used integer;
begin
  if v_max is null or new.deleted_at is not null then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('workshop_limit:' || new.shop_id::text, 0));
  if tg_op = 'INSERT' then
    -- an upsert of a row that is already here is checked as an update
    if exists (select 1 from public.workshops w where w.id = new.id) then return new; end if;
  elsif old.deleted_at is null then
    return new;
  end if;
  select count(*)::int into v_used from public.workshops w
  where w.shop_id = new.shop_id and w.id <> new.id and w.deleted_at is null;
  if v_used >= v_max then
    raise exception 'feature_limit_reached' using errcode = 'P0001', detail = v_max::text, hint = 'workshops';
  end if;
  return new;
end $$;
drop trigger if exists workshops_limit on public.workshops;
create trigger workshops_limit before insert or update on public.workshops
  for each row execute function private.guard_workshop_limit();

-- Karats the shop sells or shows, without row [p_except].
create or replace function private.karats_used(p_shop uuid, p_except uuid)
returns integer[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct k), '{}') from (
    select s.karat k from public.sales s where s.shop_id = p_shop and s.id <> p_except and s.deleted_at is null
    union all
    select p.karat from public.display_pieces p where p.shop_id = p_shop and p.id <> p_except and p.deleted_at is null and p.sale_id is null) x;
$$;

create or replace function private.guard_karat_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max integer := private.feature_limit(new.shop_id, 'shop_limits', 'karats'); v_used integer[]; v_old integer;
begin
  if v_max is null or new.deleted_at is not null then return new; end if;
  if tg_op = 'UPDATE' then
    if old.karat = new.karat then return new; end if;
  else
    execute format('select karat from public.%I where id = $1', tg_table_name) into v_old using new.id;
    if v_old is not null then return new; end if; -- an upsert: checked as an update
  end if;
  perform pg_advisory_xact_lock(hashtextextended('karat_limit:' || new.shop_id::text, 0));
  v_used := private.karats_used(new.shop_id, new.id);
  if not new.karat = any (v_used) and cardinality(v_used) >= v_max then
    raise exception 'feature_limit_reached' using errcode = 'P0001', detail = v_max::text, hint = 'karats';
  end if;
  return new;
end $$;
drop trigger if exists sales_karat_limit on public.sales;
create trigger sales_karat_limit before insert or update on public.sales
  for each row execute function private.guard_karat_limit();
drop trigger if exists display_pieces_karat_limit on public.display_pieces;
create trigger display_pieces_karat_limit before insert or update on public.display_pieces
  for each row execute function private.guard_karat_limit();

revoke execute on function private.guard_workshop_limit(), private.karats_used(uuid, uuid), private.guard_karat_limit()
  from public, anon, authenticated;

-- ---------------------------------------------------------------- app
-- As in v162, plus karats: those in use, when they are limited. An employee
-- sees only his own sales, so his device cannot work it out alone.
create or replace function private.my_features()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_shop uuid;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  v_shop := private.caller_shop();
  return jsonb_build_object(
    'shop_id', v_shop,
    'open', coalesce((select jsonb_agg(f.key order by f.sort) from public.features f
                      where v_shop is not null and private.feature_open(v_shop, f.key)), '[]'::jsonb),
    'known', coalesce((select jsonb_agg(f.key order by f.sort) from public.features f), '[]'::jsonb),
    'staff', case when v_shop is null then null else jsonb_build_object(
      'limit', private.staff_limit(v_shop), 'used', private.staff_used(v_shop)) end,
    'limits', coalesce((select jsonb_object_agg(l.feature, l.limits) from public.shop_feature_limits l
                        where l.shop_id = v_shop), '{}'::jsonb),
    'karats', case when private.feature_limit(v_shop, 'shop_limits', 'karats') is null then null
                   else to_jsonb(private.karats_used(v_shop, '00000000-0000-0000-0000-000000000000')) end,
    'server_time', now());
end $$;
revoke execute on function private.my_features() from public, anon;
grant execute on function private.my_features() to authenticated;

-- ---------------------------------------------------------------- sync
select private.sync_track(t) from unnest(array['display_pieces', 'sale_drafts']) t;

-- As in v169; the scope also says which tools are open.
create or replace function public.sync_changes(p_shop uuid, p_since bigint default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_roles text[]; v_rev bigint; v_full boolean; v_ids jsonb := '{}';
begin
  select array_agg(x order by x) into v_roles
    from unnest(array['owner', 'manager', 'sales', 'viewer']) x where private.has_role(p_shop, array[x]);
  if v_roles is null then return null; end if;
  select coalesce((select s.rev from private.sync_state s where s.shop_id = p_shop), 0) into v_rev;
  -- A number above ours: this server was put back from an older copy.
  v_full := p_since is null or p_since > v_rev
    or (select count(*) from (select 1 from private.sync_changes c where c.shop_id = p_shop and c.rev > p_since limit 1001) x) > 1000;
  if not v_full then
    select coalesce(jsonb_object_agg(t.tbl, t.ids), '{}') into v_ids from (
      select c.tbl, jsonb_agg(c.row_id) ids from private.sync_changes c
      where c.shop_id = p_shop and c.rev > p_since group by c.tbl) t;
  end if;
  return jsonb_build_object('rev', v_rev, 'full', v_full, 'ids', v_ids,
    'scope', array_to_string(v_roles, ',') || ' ' || (now() at time zone 'Asia/Damascus')::date
      || ' ' || md5(coalesce((select string_agg(f.key, ',' order by f.key) from public.features f where private.feature_open(p_shop, f.key)), '')),
    'tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_trigger t
      join pg_catalog.pg_class c on c.oid = t.tgrelid where t.tgname = 'zz_sync_note'));
end $$;
revoke all on function public.sync_changes(uuid, bigint) from public, anon;
grant execute on function public.sync_changes(uuid, bigint) to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 172 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
