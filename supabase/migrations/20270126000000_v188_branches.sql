-- v188 «الأفرع»: several branches in one shop, in the same app.
--
-- 1. Switches: branches (with the comparison of branches and staff),
--    branch_transfer, owner_panel. Closed until the shop's package, or the
--    developer, opens them. How many branches: the package's number.
-- 2. branches, and which one a record belongs to (branch_of). The tables of
--    sales, purchases, customers and pieces are untouched: a record without a
--    row there is the main branch's, so a shop with one branch changes nothing.
-- 3. branch_staff: where an employee works, and whether he may send goods or
--    confirm them. Whoever is tied to a branch reads that branch's records only
--    (the server refuses the others), and what he writes belongs to it.
-- 4. branch_stock (opening grams of the other branches, difference of the last
--    weighing), opening_edits, transfers (sent by one, confirmed by the other).
-- 5. sync_changes(): a move to another branch makes the device read again.
-- 6. The storage and restore functions know the new tables.
--
-- No calculation is touched. Deletes nothing. Safe to run twice. Not applied
-- automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('branches', 'الأفرع ومقارنة أدائها', true, false, false, 131),
  ('branch_transfer', 'نقل البضاعة بين الأفرع', true, false, false, 132),
  ('owner_panel', 'لوحة المالك', true, false, false, 133)
on conflict (key) do nothing;
update public.features set limit_keys = array['branches'] where key = 'branches';

-- ================================================================ 2. tables
create table if not exists public.branches (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 60),
  main boolean not null default false,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz,
  unique (id, shop_id)
);
create unique index if not exists branches_main_idx on public.branches (shop_id) where main;
create index if not exists branches_shop_idx on public.branches (shop_id);

create table if not exists public.branch_of (
  id uuid primary key,                         -- the record's own id
  shop_id uuid not null references public.shops(id) on delete cascade,
  branch_id uuid not null,
  foreign key (branch_id, shop_id) references public.branches (id, shop_id) on delete cascade
);
create index if not exists branch_of_branch_idx on public.branch_of (branch_id, shop_id);
create index if not exists branch_of_shop_idx on public.branch_of (shop_id);

create table if not exists public.branch_staff (
  id uuid primary key references public.members(id) on delete cascade,
  shop_id uuid not null references public.shops(id) on delete cascade,
  branch_id uuid,                              -- null = every branch
  can_send boolean not null default false,
  can_receive boolean not null default false,
  foreign key (branch_id, shop_id) references public.branches (id, shop_id) on delete cascade
);
create index if not exists branch_staff_shop_idx on public.branch_staff (shop_id);
create index if not exists branch_staff_branch_idx on public.branch_staff (branch_id, shop_id);

create table if not exists public.branch_stock (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  branch_id uuid not null,
  karat integer not null check (karat between 1 and 24),
  grams numeric not null default 0,            -- opening; the main branch's is in stock_opening
  weighed numeric,                             -- last weighing minus the book; null = none
  unique (branch_id, karat),
  foreign key (branch_id, shop_id) references public.branches (id, shop_id) on delete cascade
);
create index if not exists branch_stock_shop_idx on public.branch_stock (shop_id);

create table if not exists public.opening_edits (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  branch_id uuid not null,
  karat integer not null check (karat between 1 and 24),
  grams numeric not null,                      -- the change, + or −
  created_by uuid,
  created_at timestamptz not null default now(),
  foreign key (branch_id, shop_id) references public.branches (id, shop_id) on delete cascade
);
create index if not exists opening_edits_shop_idx on public.opening_edits (shop_id);
create index if not exists opening_edits_branch_idx on public.opening_edits (branch_id, shop_id);

create table if not exists public.transfers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  from_branch uuid not null,
  to_branch uuid not null check (to_branch <> from_branch),
  pieces uuid[] not null default '{}' check (cardinality(pieces) <= 500),
  grams jsonb not null check (jsonb_typeof(grams) = 'array' and jsonb_array_length(grams) between 1 and 500),  -- [[karat, grams], …]
  created_by uuid,
  created_at timestamptz not null default now(),
  received_by uuid,
  received_at timestamptz,
  foreign key (from_branch, shop_id) references public.branches (id, shop_id) on delete cascade,
  foreign key (to_branch, shop_id) references public.branches (id, shop_id) on delete cascade
);
create index if not exists transfers_shop_idx on public.transfers (shop_id);
create index if not exists transfers_from_idx on public.transfers (from_branch, shop_id);
create index if not exists transfers_to_idx on public.transfers (to_branch, shop_id);

-- ================================================================ 3. who sees what
-- The branch the signed-in employee is tied to; null = every branch (the owner,
-- the developer, staff of all branches, and any shop without branches open).
create or replace function private.my_branch(p_shop uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select case
    when not private.feature_open(p_shop, 'branches') then null
    when private.has_role(p_shop, '{owner}'::text[]) then null
    else (
      select case when s.id is not null then s.branch_id
                  else (select b.id from public.branches b where b.shop_id = p_shop and b.main) end
        from public.members m left join public.branch_staff s on s.id = m.id
       where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
       limit 1)
  end;
$$;

-- Asked once for a whole reading, so shops and people without a branch of their
-- own pay nothing for the rule.
create or replace function private.branch_tied() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m where m.user_id = (select auth.uid()) and m.active and private.my_branch(m.shop_id) is not null);
$$;
grant execute on function private.branch_tied() to authenticated;

-- Volatile on purpose: a new record's branch is written by its own trigger a
-- moment before this is asked.
create or replace function private.branch_visible(p_shop uuid, p_id uuid) returns boolean
language plpgsql volatile security definer set search_path = '' as $$
declare v uuid := private.my_branch(p_shop); r uuid;
begin
  if v is null then return true; end if;
  select o.branch_id into r from public.branch_of o where o.id = p_id;
  if r is null then return exists (select 1 from public.branches b where b.id = v and b.main); end if;
  return r = v;
end $$;

-- What an employee of a branch writes belongs to it, whatever app he has.
create or replace function private.branch_claim() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v uuid := private.my_branch(new.shop_id);
begin
  if v is not null and not exists (select 1 from public.branches b where b.id = v and b.main) then
    insert into public.branch_of (id, shop_id, branch_id) values (new.id, new.shop_id, v) on conflict (id) do nothing;
  end if;
  return new;
end $$;

-- An employee of a branch cannot take over a record of another one by its id.
create or replace function private.guard_branch_of() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if current_setting('app.receiving', true) = 'on' then return new; end if; -- receive_transfer below
  if private.my_branch(new.shop_id) is not null and not private.branch_visible(new.shop_id, new.id)
     and (exists (select 1 from public.sales x where x.id = new.id) or exists (select 1 from public.purchases x where x.id = new.id)
       or exists (select 1 from public.customers x where x.id = new.id) or exists (select 1 from public.display_pieces x where x.id = new.id)) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists branch_of_guard on public.branch_of;
create trigger branch_of_guard before insert on public.branch_of for each row execute function private.guard_branch_of();
revoke execute on function private.guard_branch_of() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['sales', 'purchases', 'customers', 'display_pieces'] loop
    execute format('drop trigger if exists branch_claim on public.%I', t);
    execute format('create trigger branch_claim before insert on public.%I for each row execute function private.branch_claim()', t);
    execute format('drop policy if exists %I on public.%I', t || '_branch', t);
    execute format('create policy %I on public.%I as restrictive for select to authenticated using (not (select private.branch_tied()) or private.branch_visible(shop_id, id))', t || '_branch', t);
  end loop;
  -- What hangs on a sale or a customer follows it.
  foreach t in array array['sale_payments/sale_id', 'customer_debts/customer_id', 'debt_payments/customer_id'] loop
    execute format('drop policy if exists %I on public.%I', split_part(t, '/', 1) || '_branch', split_part(t, '/', 1));
    execute format('create policy %I on public.%I as restrictive for select to authenticated using (not (select private.branch_tied()) or private.branch_visible(shop_id, %I))',
      split_part(t, '/', 1) || '_branch', split_part(t, '/', 1), split_part(t, '/', 2));
  end loop;
end $$;
grant execute on function private.my_branch(uuid), private.branch_visible(uuid, uuid) to authenticated;
revoke execute on function private.branch_claim() from public, anon, authenticated;

create or replace function private.can_send(p_shop uuid, p_from uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.has_role(p_shop, '{owner}'::text[]) or exists (
    select 1 from public.members m join public.branch_staff s on s.id = m.id
     where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active and m.role = 'manager'
       and s.can_send and (s.branch_id is null or s.branch_id = p_from));
$$;
create or replace function private.can_receive(p_shop uuid, p_to uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.has_role(p_shop, '{owner}'::text[]) or exists (
    select 1 from public.members m join public.branch_staff s on s.id = m.id
     where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active and m.role = 'manager'
       and s.can_receive and (s.branch_id is null or s.branch_id = p_to));
$$;
grant execute on function private.can_send(uuid, uuid), private.can_receive(uuid, uuid) to authenticated;

do $$
declare t record; o text := 'private.feature_open(shop_id, ''branches'')';
begin
  for t in select * from (values
    -- table, who reads, who writes
    ('branches', 'private.is_member(shop_id)', 'private.has_role(shop_id, ''{owner}''::text[])'),
    ('branch_staff', 'private.is_member(shop_id)', 'private.has_role(shop_id, ''{owner}''::text[])'),
    ('branch_of', 'private.is_member(shop_id) and coalesce(private.my_branch(shop_id) = branch_id, true)', 'private.is_member(shop_id) and coalesce(private.my_branch(shop_id) = branch_id, private.has_role(shop_id, ''{owner,manager,sales}''::text[]))'),
    ('branch_stock', 'private.has_role(shop_id, ''{owner,manager,viewer}''::text[]) and coalesce(private.my_branch(shop_id) = branch_id, true)', 'private.has_role(shop_id, ''{owner,manager}''::text[]) and coalesce(private.my_branch(shop_id) = branch_id, true)'),
    ('opening_edits', 'private.has_role(shop_id, ''{owner,manager,viewer}''::text[]) and coalesce(private.my_branch(shop_id) = branch_id, true)', 'private.has_role(shop_id, ''{owner,manager}''::text[]) and coalesce(private.my_branch(shop_id) = branch_id, true)')
  ) v(tbl, r, w) loop
    execute format('alter table public.%I enable row level security', t.tbl);
    execute format('revoke all on public.%I from anon', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_select', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_insert', t.tbl);
    execute format('drop policy if exists %I on public.%I', t.tbl || '_update', t.tbl);
    execute format('create policy %I on public.%I for select to authenticated using (%s and %s)', t.tbl || '_select', t.tbl, t.r, o);
    execute format('create policy %I on public.%I for insert to authenticated with check (%s and %s)', t.tbl || '_insert', t.tbl, t.w, o);
    execute format('create policy %I on public.%I for update to authenticated using (%s and %s) with check (%s and %s)', t.tbl || '_update', t.tbl, t.w, o, t.w, o);
  end loop;
end $$;

alter table public.transfers enable row level security;
revoke all on public.transfers from anon;
drop policy if exists transfers_select on public.transfers;
drop policy if exists transfers_insert on public.transfers;
create policy transfers_select on public.transfers for select to authenticated using (
  private.is_member(shop_id) and private.feature_open(shop_id, 'branches') -- a seller must know which pieces are on their way
  and coalesce(private.my_branch(shop_id) in (from_branch, to_branch), true));
create policy transfers_insert on public.transfers for insert to authenticated with check (
  received_at is null and received_by is null and private.can_send(shop_id, from_branch)
  and private.feature_open(shop_id, 'branches') and private.feature_open(shop_id, 'branch_transfer'));

-- Sent pieces must be on display in the sending branch and on no other way.
create or replace function private.guard_transfer() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_main boolean;
begin
  if exists (select 1 from public.transfers t where t.id = new.id) then return new; end if; -- sent twice
  if cardinality(new.pieces) > 0 then
    perform pg_advisory_xact_lock(hashtextextended('transfer:' || new.shop_id::text, 0));
    select main into v_main from public.branches where id = new.from_branch;
    if (select count(*) from public.display_pieces p left join public.branch_of o on o.id = p.id
         where p.shop_id = new.shop_id and p.id = any(new.pieces) and p.deleted_at is null and p.sale_id is null
           and (o.branch_id = new.from_branch or (o.id is null and v_main))) <> cardinality(new.pieces)
       or exists (select 1 from public.transfers t where t.shop_id = new.shop_id and t.received_at is null and t.pieces && new.pieces) then
      raise exception 'pieces not available' using errcode = '23514';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists transfers_guard on public.transfers;
create trigger transfers_guard before insert on public.transfers for each row execute function private.guard_transfer();

-- The receiving branch confirms: from here the goods are its own.
create or replace function private.receive_transfer(p_id uuid) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare t public.transfers; v_rev bigint;
begin
  if not private.client_build_ok() then raise exception 'update required' using errcode = 'GS426'; end if;
  select * into t from public.transfers where id = p_id for update;
  if not found or not private.can_receive(t.shop_id, t.to_branch) or not private.feature_open(t.shop_id, 'branches') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if t.received_at is not null then return t.received_at; end if; -- pressed twice
  update public.transfers set received_at = now(), received_by = (select auth.uid()) where id = p_id;
  perform set_config('app.receiving', 'on', true);
  insert into public.branch_of (id, shop_id, branch_id) select x, t.shop_id, t.to_branch from unnest(t.pieces) x
    on conflict (id) do update set branch_id = excluded.branch_id;
  perform set_config('app.receiving', '', true);
  -- The pieces did not change, but who may see them did: the devices of both
  -- branches ask for them again (v169).
  insert into private.sync_state as s (shop_id, rev) values (t.shop_id, 1)
    on conflict (shop_id) do update set rev = s.rev + 1 returning s.rev into v_rev;
  perform set_config('app.sync_rev', t.shop_id::text || ' ' || v_rev, true);
  insert into private.sync_changes (shop_id, tbl, row_id, rev) select t.shop_id, 'display_pieces', x, v_rev from unnest(t.pieces) x
    on conflict (shop_id, tbl, row_id) do update set rev = excluded.rev;
  return now();
end $$;
create or replace function public.receive_transfer(p_id uuid) returns timestamptz
language sql security invoker set search_path = '' as $$ select private.receive_transfer(p_id); $$;
revoke execute on function private.guard_transfer(), private.receive_transfer(uuid), public.receive_transfer(uuid) from public, anon;
grant execute on function private.receive_transfer(uuid), public.receive_transfer(uuid) to authenticated;

-- The package's number of branches (the main one counts).
create or replace function private.guard_branch_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_max integer := private.feature_limit(new.shop_id, 'branches', 'branches'); v_used integer;
begin
  if v_max is null or exists (select 1 from public.branches b where b.id = new.id) then return new; end if;
  perform pg_advisory_xact_lock(hashtextextended('branches:' || new.shop_id::text, 0));
  select count(*)::int into v_used from public.branches b where b.shop_id = new.shop_id;
  if v_used >= v_max then raise exception 'feature_limit_reached' using errcode = 'P0001', detail = v_max::text, hint = 'branches'; end if;
  return new;
end $$;
drop trigger if exists branches_limit on public.branches;
create trigger branches_limit before insert on public.branches for each row execute function private.guard_branch_limit();
revoke execute on function private.guard_branch_limit() from public, anon, authenticated;

-- created_by is whoever signed in, never what the app says.
create or replace function private.stamp_maker() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.created_by := coalesce((select auth.uid()), new.created_by);
  return new;
end $$;
revoke execute on function private.stamp_maker() from public, anon, authenticated;

do $$
declare t text;
begin
  drop trigger if exists branches_stamp on public.branches;
  create trigger branches_stamp before insert or update on public.branches for each row execute function private.stamp();
  foreach t in array array['transfers', 'opening_edits'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_maker', t);
    execute format('create trigger %I before insert on public.%I for each row execute function private.stamp_maker()', t || '_maker', t);
  end loop;
  foreach t in array array['branches', 'branch_of', 'branch_staff', 'branch_stock', 'opening_edits', 'transfers'] loop
    if t <> 'branch_of' then -- written by the triggers of other tables too, which have their own check
      execute format('drop trigger if exists %I on public.%I', t || '_guard_build', t);
      execute format('create trigger %I before insert or update or delete on public.%I for each row execute function private.guard_client_build()', t || '_guard_build', t);
    end if;
    perform private.sync_track(t);
  end loop;
end $$;

-- ================================================================ 5. sync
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
      || ' ' || md5(coalesce((select string_agg(f.key, ',' order by f.key) from public.features f where private.feature_open(p_shop, f.key)), ''))
      || coalesce(' ' || private.my_branch(p_shop), ''),
    'tables', (select coalesce(jsonb_agg(c.relname), '[]') from pg_catalog.pg_trigger t
      join pg_catalog.pg_class c on c.oid = t.tgrelid where t.tgname = 'zz_sync_note'));
end $$;
revoke all on function public.sync_changes(uuid, bigint) from public, anon;
grant execute on function public.sync_changes(uuid, bigint) to authenticated;

-- ================================================================ 6. storage and restore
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
                       'scrap_purchases','workshops','workshop_moves','shop_orders','display_pieces','sale_drafts','customer_occasions','price_targets','show_links',
                       'branches','branch_of','branch_staff','branch_stock','opening_edits','transfers');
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
  delete from public.transfers      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.opening_edits  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.branch_stock   where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.branch_of      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.branches       where shop_id = p_shop; get diagnostics k = row_count; n := n + k; -- a copy goes into an empty shop only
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
    'customer_occasions','price_targets','show_links','branches','branch_of','branch_stock','opening_edits','transfers','shop_settings'];
$$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 188 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
