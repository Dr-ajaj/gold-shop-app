-- v190 «كل فرع حسابه لحاله»: expenses, the cash close, scrap, workshops and
-- orders follow the branch too (REFERENCE §72), as sales have since v188.
--
-- 1. They belong to the branch of whoever writes them; whoever is tied to a
--    branch reads his own only. A record without a row in branch_of is the
--    main branch's, so everything written until now stays there, and a shop
--    with one branch notices nothing. The owner reads every branch.
-- 2. One cash close per day and branch (it was per day).
-- 3. The change log and the opening grams of the main branch: an employee of
--    another branch no longer reads them.
-- 4. «رسالة نهاية اليوم»: with several branches, a line for each after the total.
--
-- No calculation is touched. Deletes nothing. Needs v189. Safe to run twice.
-- Not applied automatically.

-- ================================================================ 1. whose it is
-- Records that have a branch of their own.
create or replace function private.branch_tables() returns text[]
language sql immutable set search_path = '' as $$
  select array['sales', 'purchases', 'customers', 'display_pieces', 'expenses', 'cash_closes', 'scrap_purchases', 'workshops', 'shop_orders'];
$$;
revoke all on function private.branch_tables() from public, anon, authenticated;

-- An employee of a branch cannot take over a record of another one by its id.
create or replace function private.guard_branch_of() returns trigger
language plpgsql security definer set search_path = '' as $$
declare t text; v_there boolean;
begin
  if current_setting('app.receiving', true) = 'on' then return new; end if; -- receive_transfer (v188)
  if private.my_branch(new.shop_id) is not null and not private.branch_visible(new.shop_id, new.id) then
    foreach t in array private.branch_tables() loop
      execute format('select exists (select 1 from public.%I x where x.id = $1)', t) into v_there using new.id;
      if v_there then raise exception 'not allowed' using errcode = '42501'; end if;
    end loop;
  end if;
  return new;
end $$;
revoke execute on function private.guard_branch_of() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['expenses', 'cash_closes', 'scrap_purchases', 'workshops', 'shop_orders'] loop
    execute format('drop trigger if exists branch_claim on public.%I', t);
    execute format('create trigger branch_claim before insert on public.%I for each row execute function private.branch_claim()', t);
    execute format('drop policy if exists %I on public.%I', t || '_branch', t);
    execute format('create policy %I on public.%I as restrictive for select to authenticated using (not (select private.branch_tied()) or private.branch_visible(shop_id, id))', t || '_branch', t);
  end loop;
end $$;
-- A move follows its workshop.
drop policy if exists workshop_moves_branch on public.workshop_moves;
create policy workshop_moves_branch on public.workshop_moves as restrictive for select to authenticated
  using (not (select private.branch_tied()) or private.branch_visible(shop_id, workshop_id));

-- ================================================================ 2. the cash close
-- The branch of a record; null only in a shop without branches.
create or replace function private.branch_id_of(p_shop uuid, p_id uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select coalesce((select o.branch_id from public.branch_of o where o.id = p_id),
                  (select b.id from public.branches b where b.shop_id = p_shop and b.main));
$$;
revoke all on function private.branch_id_of(uuid, uuid) from public, anon, authenticated;

create or replace function private.one_close_per_day() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('cash_close:' || new.shop_id::text || new.date::text, 0));
  if new.deleted_at is null then
    update public.cash_closes c set deleted_at = now()
     where c.shop_id = new.shop_id and c.date = new.date and c.id <> new.id and c.deleted_at is null
       and private.branch_id_of(c.shop_id, c.id) is not distinct from private.branch_id_of(new.shop_id, new.id);
  end if;
  return null;
end $$;
revoke execute on function private.one_close_per_day() from public, anon, authenticated;

-- ================================================================ 3. what an employee of a branch no longer reads
create or replace function private.log_visible(p_shop uuid, p_entity text, p_id uuid, p_details jsonb, p_user uuid) returns boolean
language plpgsql volatile security definer set search_path = '' as $$
declare v uuid := private.my_branch(p_shop); v_parent uuid; v_col text;
begin
  if v is null then return true; end if;
  if p_entity = any (private.branch_tables()) or p_entity = 'sale_payments' then -- a payment is logged under its sale
    return private.branch_visible(p_shop, p_id);
  end if;
  if p_entity in ('customer_debts', 'debt_payments', 'workshop_moves') then
    v_col := case p_entity when 'workshop_moves' then 'workshop_id' else 'customer_id' end;
    v_parent := coalesce(p_details -> 'new' ->> v_col, p_details -> 'old' ->> v_col)::uuid;
    if v_parent is null then
      execute format('select x.%I from public.%I x where x.id = $1', v_col, p_entity) into v_parent using p_id;
    end if;
    return v_parent is not null and private.branch_visible(p_shop, v_parent);
  end if;
  -- Everything else (sign-ins, settings): what he and his colleagues did.
  return p_user = (select auth.uid()) or exists (
    select 1 from public.members m left join public.branch_staff s on s.id = m.id
     where m.shop_id = p_shop and m.user_id = p_user and m.role <> 'owner'
       and case when s.id is not null then s.branch_id
                else (select b.id from public.branches b where b.shop_id = p_shop and b.main) end = v);
end $$;
revoke all on function private.log_visible(uuid, text, uuid, jsonb, uuid) from public, anon;
grant execute on function private.log_visible(uuid, text, uuid, jsonb, uuid) to authenticated;
drop policy if exists activity_log_branch on public.activity_log;
create policy activity_log_branch on public.activity_log as restrictive for select to authenticated
  using (not (select private.branch_tied()) or private.log_visible(shop_id, entity, entity_id, details, user_id));

-- The other branches keep theirs in branch_stock.
create or replace function private.in_main_branch(p_shop uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select b.main from public.branches b where b.id = private.my_branch(p_shop)), true);
$$;
revoke all on function private.in_main_branch(uuid) from public, anon;
grant execute on function private.in_main_branch(uuid) to authenticated;
drop policy if exists stock_opening_branch on public.stock_opening;
create policy stock_opening_branch on public.stock_opening as restrictive for all to authenticated
  using (not (select private.branch_tied()) or private.in_main_branch(shop_id))
  with check (not (select private.branch_tied()) or private.in_main_branch(shop_id));

-- ================================================================ 4. رسالة نهاية اليوم
-- The cash drawer of one day in words; p_branch null = the whole shop.
create or replace function private.day_cash_text(p_shop uuid, p_day date, p_branch uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare c public.cash_closes; keys int; diff numeric; other boolean;
begin
  select * into c from public.cash_closes x
   where x.shop_id = p_shop and x.date = p_day and x.deleted_at is null
     and (p_branch is null or private.branch_id_of(p_shop, x.id) = p_branch)
   order by x.created_at desc limit 1;
  if c.id is null then return 'لم يُغلق اليوم'; end if;
  -- Only the riyal drawers that were counted.
  select count(*), coalesce(sum((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)), 0)
    into keys, diff from jsonb_object_keys(c.counted) k where k like '%\_sar';
  select exists (select 1 from jsonb_object_keys(c.counted) k
   where k not like '%\_sar' and abs((c.counted ->> k)::numeric - coalesce((c.expected ->> k)::numeric, 0)) >= 0.01) into other;
  return case
    when diff <= -0.01 then 'ناقص ' || to_char(-diff, 'FM999999990.00') || ' ر.س'
    when diff >= 0.01 then 'زائد ' || to_char(diff, 'FM999999990.00') || ' ر.س'
    when other then 'يوجد فرق بعملة أخرى'
    else 'مطابق' end;
end $$;
revoke all on function private.day_cash_text(uuid, date, uuid) from public, anon, authenticated;

create or replace function private.day_summary_text(p_shop uuid, p_day date) returns text
language plpgsql stable security definer set search_path = '' as $$
declare n int; w numeric; usd numeric; t text; b record;
  v_cash boolean := private.feature_open(p_shop, 'cashbox');
  v_many boolean := private.feature_open(p_shop, 'branches') and (select count(*) from public.branches where shop_id = p_shop) > 1;
begin
  select count(*), coalesce(sum(s.weight), 0), coalesce(sum(s.received_usd), 0) into n, w, usd
    from public.sales s
   where s.shop_id = p_shop and s.date = p_day and s.deleted_at is null and s.returned_at is null;
  t := case when n = 0 then 'لا توجد مبيعات اليوم'
       else 'المبيعات: ' || n || ' · الوزن: ' || to_char(w, 'FM999999990.00') || ' جم'
            || ' · المستلم: ' || to_char(usd * 3.75, 'FM999999990.00') || ' ر.س' end;
  if not v_many then
    return t || case when v_cash then E'\n' || 'الصندوق: ' || private.day_cash_text(p_shop, p_day, null) else '' end;
  end if;
  for b in select x.id, x.name from public.branches x where x.shop_id = p_shop order by x.main desc, x.created_at loop
    select count(*), coalesce(sum(s.received_usd), 0) into n, usd
      from public.sales s
     where s.shop_id = p_shop and s.date = p_day and s.deleted_at is null and s.returned_at is null
       and private.branch_id_of(p_shop, s.id) = b.id;
    t := t || E'\n' || b.name || ': ' || n || case when n > 0 then ' بـ ' || to_char(usd * 3.75, 'FM999999990.00') || ' ر.س' else '' end
           || case when v_cash then ' · الصندوق ' || private.day_cash_text(p_shop, p_day, b.id) else '' end;
  end loop;
  -- A notification holds 180 letters: many branches are told in fewer words.
  return case when char_length(t) > 180 then replace(replace(t, ' ر.س', ''), ' · الصندوق ', ' · ') else t end;
end $$;
revoke execute on function private.day_summary_text(uuid, date) from public, anon, authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 190 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
