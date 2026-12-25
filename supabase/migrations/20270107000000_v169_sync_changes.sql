-- v169: what changed since the last sync. A device used to download every row
-- of the shop every 30 seconds; it now asks sync_changes() and fetches only the
-- records listed there. Adds triggers only: no table or number of the shop
-- changes, and an app without it keeps the full download.
create table if not exists private.sync_state (
  shop_id uuid primary key references public.shops(id) on delete cascade,
  rev bigint not null default 0
);
create table if not exists private.sync_changes (
  shop_id uuid not null references public.shops(id) on delete cascade,
  tbl text not null,
  row_id uuid not null,
  rev bigint not null,
  primary key (shop_id, tbl, row_id)
);
create index if not exists sync_changes_rev_idx on private.sync_changes (shop_id, rev);

-- One number per shop, up by one per transaction. Runs at commit (deferred), so
-- the row of sync_state is the last lock a transaction takes: no deadlocks, and
-- a device that saw number N has nothing below N still on its way.
-- Arguments: name to record under, column holding the record's id ('' = the
-- table is read as a whole).
create or replace function private.note_change() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  r jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_shop uuid := (r->>'shop_id')::uuid;
  v_id uuid := coalesce(nullif(r->>tg_argv[1], '')::uuid, '00000000-0000-0000-0000-000000000000');
  v_mine text := coalesce(current_setting('app.sync_rev', true), '');
  v_rev bigint;
begin
  if split_part(v_mine, ' ', 1) = v_shop::text then
    v_rev := split_part(v_mine, ' ', 2)::bigint;
  else
    -- The shop itself is being deleted: nothing to note.
    if not exists (select 1 from public.shops s where s.id = v_shop) then return null; end if;
    insert into private.sync_state as s (shop_id, rev) values (v_shop, 1)
      on conflict (shop_id) do update set rev = s.rev + 1 returning s.rev into v_rev;
    perform set_config('app.sync_rev', v_shop::text || ' ' || v_rev, true);
  end if;
  insert into private.sync_changes as c (shop_id, tbl, row_id, rev) values (v_shop, tg_argv[0], v_id, v_rev)
    on conflict (shop_id, tbl, row_id) do update set rev = excluded.rev where c.rev <> excluded.rev;
  return null;
end $$;
revoke all on function private.note_change() from public;

-- A later migration that adds a synced table calls this for it. A table without
-- it is still downloaded whole.
create or replace function private.sync_track(p_table text, p_as text default null, p_id text default 'id') returns void
language plpgsql set search_path = '' as $$
begin
  if to_regclass('public.' || quote_ident(p_table)) is null then return; end if;
  execute format('drop trigger if exists zz_sync_note on public.%I', p_table);
  execute format('create constraint trigger zz_sync_note after insert or update or delete on public.%I
    deferrable initially deferred for each row execute function private.note_change(%L, %L)', p_table, coalesce(p_as, p_table), p_id);
end $$;
revoke all on function private.sync_track(text, text, text) from public;

select private.sync_track(t) from unnest(array['sales', 'purchases', 'customers', 'debt_payments', 'customer_debts',
  'expenses', 'cash_closes', 'members', 'scrap_purchases', 'workshops', 'workshop_moves', 'shop_orders']) t;
select private.sync_track('sale_payments', 'sales', 'sale_id'); -- payments are read with their sale
select private.sync_track(t, null, '') from unnest(array['shop_settings', 'stock_opening', 'price_snapshots']) t;

-- {rev, scope, tables, full, ids: {table: [id, …]}}, or null for an account
-- that may not read this shop. `scope` changes when what the account may see
-- does (its role, and the day: «sales» sees today only); `full` = read all.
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
    'scope', array_to_string(v_roles, ',') || ' ' || (now() at time zone 'Asia/Damascus')::date,
    'tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_trigger t
      join pg_catalog.pg_class c on c.oid = t.tgrelid where t.tgname = 'zz_sync_note'));
end $$;
revoke all on function public.sync_changes(uuid, bigint) from public, anon;
grant execute on function public.sync_changes(uuid, bigint) to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 169 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
