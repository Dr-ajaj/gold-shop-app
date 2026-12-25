-- v166: records are never lost and never half saved (security review, 2026-12-25).
--
-- 1. A deleted customer, debt, payment, expense, sale, purchase or cash close
--    stays in its table with deleted_at. The apps no longer see it; the
--    developer can list deleted customers and put one back with its records.
--    Older apps keep sending DELETE: it is turned into the same mark.
-- 2. save_records(): a sale with its payments (a basket, an exchange) is
--    saved whole or not at all, and an edit made on an older copy of a sale
--    is refused (GS411) instead of overwriting the newer one.
-- 3. A new weight must be above zero; the amount received must be the sum of
--    the payments sent with it.
--
-- The calculation is not touched. Apps older than this keep working.
-- Safe to run twice. Not applied automatically.

-- ================================================================ 1. deleted_at
alter table public.customers      add column if not exists deleted_at timestamptz;
alter table public.customer_debts add column if not exists deleted_at timestamptz;
alter table public.debt_payments  add column if not exists deleted_at timestamptz;
alter table public.expenses       add column if not exists deleted_at timestamptz;
alter table public.cash_closes    add column if not exists deleted_at timestamptz;

-- Apps show every row of these tables, so a deleted one is hidden here.
-- (sales and purchases are filtered by the apps already.)
do $$
declare t text;
begin
  foreach t in array array['customers','customer_debts','debt_payments','expenses','cash_closes'] loop
    execute format('drop policy if exists %I on public.%I', t || '_not_deleted', t);
    execute format('create policy %I on public.%I as restrictive for select to authenticated using (deleted_at is null)', t || '_not_deleted', t);
  end loop;
end $$;

-- Marks the row for the DELETE trigger below; the policies checked the DELETE.
create or replace function private.mark_deleted(p_table text, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if pg_trigger_depth() = 0 then raise exception 'not allowed' using errcode = '42501'; end if;
  execute format('update public.%I set deleted_at = now() where id = $1 and deleted_at is null', p_table) using p_id;
end $$;

create or replace function private.customer_in_use(p_shop uuid, p_id uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select pg_trigger_depth() > 0 and (
       exists (select 1 from public.sales where shop_id = p_shop and customer_id = p_id and deleted_at is null)
    or exists (select 1 from public.purchases where shop_id = p_shop and customer_id = p_id and deleted_at is null)
    or exists (select 1 from public.customer_debts where shop_id = p_shop and customer_id = p_id and deleted_at is null)
    or exists (select 1 from public.debt_payments where shop_id = p_shop and customer_id = p_id and deleted_at is null));
$$;

-- A DELETE from an app keeps the row. The server's own functions (reset of a
-- shop, removal of a shop) run as another role and really delete.
create or replace function private.keep_deleted() returns trigger
language plpgsql set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return old; end if;
  -- Same rule as the foreign keys had: no live record is left without its customer.
  if tg_table_name = 'customers' and private.customer_in_use(old.shop_id, old.id) then
    raise exception 'the customer still has records' using errcode = '23503';
  end if;
  perform private.mark_deleted(tg_table_name, old.id);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['customers','customer_debts','debt_payments','expenses','cash_closes','sales','purchases'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_keep_deleted', t);
    execute format('create trigger %I before delete on public.%I for each row execute function private.keep_deleted()', t || '_keep_deleted', t);
  end loop;
end $$;

-- A customer with every record, in one step.
create or replace function private.delete_customer(p_shop uuid, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_role(p_shop, array['owner','manager']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  update public.debt_payments d set deleted_at = now()
   where d.shop_id = p_shop and d.deleted_at is null
     and (d.customer_id = p_id or d.sale_id in (select s.id from public.sales s where s.shop_id = p_shop and s.customer_id = p_id));
  update public.customer_debts set deleted_at = now() where shop_id = p_shop and customer_id = p_id and deleted_at is null;
  update public.sales          set deleted_at = now() where shop_id = p_shop and customer_id = p_id and deleted_at is null;
  update public.purchases      set deleted_at = now() where shop_id = p_shop and customer_id = p_id and deleted_at is null;
  update public.customers      set deleted_at = now() where shop_id = p_shop and id = p_id and deleted_at is null;
end $$;
create or replace function public.delete_customer(p_shop uuid, p_id uuid) returns void
language sql security invoker set search_path = '' as $$ select private.delete_customer(p_shop, p_id); $$;

-- Developer: deleted customers, and putting one back.
create or replace function private.deleted_customers(p_shop uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'deleted_at', c.deleted_at,
      'sales', (select count(*) from public.sales s where s.shop_id = p_shop and s.customer_id = c.id)) order by c.deleted_at desc)
    from public.customers c where c.shop_id = p_shop and c.deleted_at is not null), '[]');
end $$;
create or replace function public.deleted_customers(p_shop uuid) returns jsonb
language sql stable security invoker set search_path = '' as $$ select private.deleted_customers(p_shop); $$;

create or replace function private.restore_customer(p_shop uuid, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare t0 timestamptz; t1 timestamptz;
begin
  perform private.require_developer();
  select deleted_at into t1 from public.customers where shop_id = p_shop and id = p_id and deleted_at is not null for update;
  if t1 is null then raise exception 'customer not found' using errcode = 'P0002'; end if;
  -- What was deleted with the customer comes back, not what was deleted on its
  -- own before. Older apps send the records one by one, just before it.
  t0 := t1 - interval '2 minutes';
  update public.customers      set deleted_at = null where id = p_id;
  update public.sales          set deleted_at = null where shop_id = p_shop and customer_id = p_id and deleted_at between t0 and t1;
  update public.purchases      set deleted_at = null where shop_id = p_shop and customer_id = p_id and deleted_at between t0 and t1;
  update public.customer_debts set deleted_at = null where shop_id = p_shop and customer_id = p_id and deleted_at between t0 and t1;
  update public.debt_payments d set deleted_at = null
   where d.shop_id = p_shop and d.deleted_at between t0 and t1
     and (d.customer_id = p_id or d.sale_id in (select s.id from public.sales s where s.shop_id = p_shop and s.customer_id = p_id));
end $$;
create or replace function public.restore_customer(p_shop uuid, p_id uuid) returns void
language sql security invoker set search_path = '' as $$ select private.restore_customer(p_shop, p_id); $$;

-- ================================================================ 2. save_records
-- p_sales: [{"row": <sales row>, "payments": [<sale_payments row>...], "base": <text>}]
--   base = the updated_at this device last had from the server ('' = never
--   edited, 'new' = not there yet, absent = not checked).
-- p_purchases: [<purchases row>...] (the old gold of an exchange).
-- Runs with the caller's own rights (same policies as a direct write).
-- Returns {"<sale id>": "<updated_at>"|null}.
create or replace function public.save_records(p_shop uuid, p_sales jsonb, p_purchases jsonb default '[]') returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  x jsonb; v_row jsonb; v_pays jsonb; v_base text;
  n public.sales; o public.sales; v_found boolean; v_same boolean; v_old_pays jsonb; v_new_pays jsonb;
  v_sum numeric; v_upd timestamptz; v_out jsonb := '{}';
begin
  for x in select * from jsonb_array_elements(p_sales) loop
    v_row := (x -> 'row') || jsonb_build_object('shop_id', p_shop);
    v_pays := coalesce(x -> 'payments', '[]');
    v_base := x ->> 'base';
    n := jsonb_populate_record(null::public.sales, v_row);
    n.fee := coalesce(n.fee, 0); n.debt_usd := coalesce(n.debt_usd, 0); n.received_usd := coalesce(n.received_usd, 0);

    select * into o from public.sales s where s.id = n.id and s.shop_id = p_shop;
    v_found := found;
    select coalesce(jsonb_agg(p order by p::text), '[]') into v_new_pays from (
      select jsonb_build_object('m', r.method, 'c', r.currency, 'a', trim_scale(r.amount), 'r', trim_scale(r.rate), 'x', coalesce(r.is_change, false)) p
      from jsonb_populate_recordset(null::public.sale_payments, v_pays) r) q;

    if v_found then
      if n.deleted_at is null then n.deleted_at := o.deleted_at; end if;
      select coalesce(jsonb_agg(p order by p::text), '[]') into v_old_pays from (
        select jsonb_build_object('m', r.method, 'c', r.currency, 'a', trim_scale(r.amount), 'r', trim_scale(r.rate), 'x', r.is_change) p
        from public.sale_payments r where r.sale_id = n.id and r.shop_id = p_shop) q;
      v_same := v_old_pays = v_new_pays
        and (o.date, o.karat, o.price, o.weight, o.received_usd, o.fee, coalesce(o.note, ''), o.customer_id, o.debt_usd, o.deleted_at, o.returned_at, o.exchange_id)
          is not distinct from
            (n.date, n.karat, n.price, n.weight, n.received_usd, n.fee, coalesce(n.note, ''), n.customer_id, n.debt_usd, n.deleted_at, n.returned_at, n.exchange_id);
      if v_same then  -- sent twice (the first answer was lost)
        v_out := v_out || jsonb_build_object(n.id, o.updated_at);
        continue;
      end if;
      if v_base is not null and (v_base = 'new' or o.updated_at is distinct from nullif(v_base, '')::timestamptz) then
        raise exception 'the sale was changed on another device' using errcode = 'GS411', detail = n.id::text;
      end if;
    end if;

    -- An exchange pays only the difference, so its two numbers differ.
    if n.exchange_id is null and jsonb_array_length(v_pays) > 0
       and (not v_found or n.received_usd <> o.received_usd or v_old_pays <> v_new_pays) then
      select sum(case when coalesce(r.is_change, false) then -1 else 1 end
                 * case when r.currency = 'USD' then r.amount else r.amount / nullif(r.rate, 0) end)
        into v_sum from jsonb_populate_recordset(null::public.sale_payments, v_pays) r
       having bool_and(r.currency = 'USD' or r.rate > 0);
      if abs(v_sum - n.received_usd) > greatest(0.05, abs(n.received_usd) * 0.001) then
        raise exception 'received % is not the sum of the payments %', n.received_usd, v_sum using errcode = '23514';
      end if;
    end if;

    if v_found then
      update public.sales set date = n.date, karat = n.karat, price = n.price, weight = n.weight, received_usd = n.received_usd,
        fee = n.fee, note = n.note, customer_id = n.customer_id, debt_usd = n.debt_usd, deleted_at = n.deleted_at,
        returned_at = n.returned_at, exchange_id = n.exchange_id
      where id = n.id and shop_id = p_shop
        and updated_at is not distinct from o.updated_at   -- nobody changed it since the read above
      returning updated_at into v_upd;
      if not found then
        if exists (select 1 from public.sales s where s.id = n.id and s.updated_at is distinct from o.updated_at) then
          raise exception 'the sale was changed on another device' using errcode = 'GS411', detail = n.id::text;
        end if;
        raise exception 'not allowed' using errcode = '42501';
      end if;
      delete from public.sale_payments where sale_id = n.id and shop_id = p_shop;
    else
      insert into public.sales (id, shop_id, date, karat, price, weight, received_usd, fee, note, customer_id, debt_usd, deleted_at, returned_at, exchange_id)
      values (n.id, p_shop, n.date, n.karat, n.price, n.weight, n.received_usd, n.fee, n.note, n.customer_id, n.debt_usd, n.deleted_at, n.returned_at, n.exchange_id);
      v_upd := null;
    end if;
    insert into public.sale_payments (shop_id, sale_id, method, currency, amount, rate, is_change)
    select p_shop, n.id, r.method, r.currency, r.amount, r.rate, coalesce(r.is_change, false)
    from jsonb_populate_recordset(null::public.sale_payments, v_pays) r;
    v_out := v_out || jsonb_build_object(n.id, v_upd);
  end loop;

  insert into public.purchases (id, shop_id, date, karat, price, weight, total, note, customer_id, exchange_id)
  select r.id, p_shop, r.date, r.karat, r.price, r.weight, r.total, r.note, r.customer_id, r.exchange_id
  from jsonb_populate_recordset(null::public.purchases, p_purchases) r
  where not exists (select 1 from public.purchases p where p.id = r.id);  -- sent twice
  return v_out;
end $$;

-- ================================================================ 3. weight
-- Only a new or changed weight: an old row can still be edited or deleted.
create or replace function private.check_weight() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not (new.weight > 0) and (tg_op = 'INSERT' or new.weight is distinct from old.weight) then
    raise exception 'weight must be above zero' using errcode = '23514';
  end if;
  return new;
end $$;
drop trigger if exists sales_check_weight on public.sales;
create trigger sales_check_weight before insert or update on public.sales for each row execute function private.check_weight();
drop trigger if exists purchases_check_weight on public.purchases;
create trigger purchases_check_weight before insert or update on public.purchases for each row execute function private.check_weight();

-- ================================================================ grants
revoke execute on function private.mark_deleted(text, uuid), private.customer_in_use(uuid, uuid), private.keep_deleted(), private.check_weight(),
  private.delete_customer(uuid, uuid), private.deleted_customers(uuid), private.restore_customer(uuid, uuid),
  public.delete_customer(uuid, uuid), public.deleted_customers(uuid), public.restore_customer(uuid, uuid),
  public.save_records(uuid, jsonb, jsonb) from public, anon;
grant execute on function private.mark_deleted(text, uuid), private.customer_in_use(uuid, uuid), private.delete_customer(uuid, uuid), private.deleted_customers(uuid),
  private.restore_customer(uuid, uuid), public.delete_customer(uuid, uuid), public.deleted_customers(uuid),
  public.restore_customer(uuid, uuid), public.save_records(uuid, jsonb, jsonb) to authenticated;
