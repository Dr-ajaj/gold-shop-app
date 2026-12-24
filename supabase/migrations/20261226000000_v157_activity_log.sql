-- v157: the change log («من غيّر شو») also covers sale payments, the cash
-- close, the settings and the opening stock; and the owner's «تنظيف» and
-- «تصفير» no longer touch it (the developer's calls still do).

create or replace function private.log_activity() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; o jsonb; v_action text; v_details jsonb;
begin
  -- the shop itself is being removed: nothing to hang the row on
  if tg_op = 'DELETE' and not exists (select 1 from public.shops s where s.id = old.shop_id) then
    return null;
  end if;
  if tg_op = 'DELETE' then r := to_jsonb(old); else r := to_jsonb(new); end if;
  if tg_op = 'INSERT' then
    v_action := 'add'; v_details := jsonb_build_object('new', r);
  elsif tg_op = 'UPDATE' then
    o := to_jsonb(old);
    v_details := jsonb_build_object('changed', coalesce((
      select jsonb_object_agg(n.key, jsonb_build_object('old', o -> n.key, 'new', n.value))
      from jsonb_each(r) n
      where o -> n.key is distinct from n.value
        and n.key not in ('updated_at','updated_by')), '{}'::jsonb));
    if v_details -> 'changed' = '{}'::jsonb then return null; end if;
    if o ->> 'deleted_at' is null and r ->> 'deleted_at' is not null then
      v_action := 'delete'; v_details := v_details || jsonb_build_object('soft', true);
    else
      v_action := 'edit';
    end if;
  else
    v_action := 'delete'; v_details := jsonb_build_object('old', r);
  end if;
  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  values ((r ->> 'shop_id')::uuid, (select auth.uid()), (select auth.jwt() ->> 'email'),
          v_action, tg_table_name, (r ->> 'id')::uuid, v_details);
  return null;
end $$;

-- A sale that is saved again rewrites all its payment lines (delete, then
-- insert). A line that comes back unchanged is not a change: drop the pair.
create or replace function private.log_sale_payment()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r jsonb; v_old uuid;
begin
  if tg_op = 'DELETE' then
    if not exists (select 1 from public.shops s where s.id = old.shop_id) then return null; end if;
    r := to_jsonb(old);
  else
    r := to_jsonb(new);
    select l.id into v_old from public.activity_log l
     where l.shop_id = new.shop_id and l.entity = 'sale_payments' and l.action = 'delete'
       and l.user_id is not distinct from (select auth.uid())
       and l.at > now() - interval '2 minutes'
       and (l.details -> 'old') - 'id' = r - 'id'
     order by l.at desc limit 1;
    if v_old is not null and tg_op = 'INSERT' then
      delete from public.activity_log where id = v_old;
      return null;
    end if;
  end if;
  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  values ((r ->> 'shop_id')::uuid, (select auth.uid()), (select auth.jwt() ->> 'email'),
          case tg_op when 'INSERT' then 'add' when 'DELETE' then 'delete' else 'edit' end,
          'sale_payments', (r ->> 'sale_id')::uuid,
          case tg_op when 'INSERT' then jsonb_build_object('new', r)
                     when 'DELETE' then jsonb_build_object('old', r)
                     else jsonb_build_object('old', to_jsonb(old), 'new', r) end);
  return null;
end $$;
revoke execute on function private.log_sale_payment() from public, anon, authenticated;

drop trigger if exists sale_payments_log on public.sale_payments;
create trigger sale_payments_log after insert or update or delete on public.sale_payments
  for each row execute function private.log_sale_payment();
drop trigger if exists cash_closes_log on public.cash_closes;
create trigger cash_closes_log after insert or update or delete on public.cash_closes
  for each row execute function private.log_activity();
drop trigger if exists shop_settings_log on public.shop_settings;
create trigger shop_settings_log after insert or update or delete on public.shop_settings
  for each row execute function private.log_activity();
drop trigger if exists stock_opening_log on public.stock_opening;
create trigger stock_opening_log after insert or update or delete on public.stock_opening
  for each row execute function private.log_activity();

create or replace function private.storage_prune(p_shop uuid, p_keep_days int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_cut timestamptz; n1 int; n2 int; n3 int; n4 int; n5 int; n6 int;
begin
  perform private.require_owner_or_developer(p_shop);
  if p_keep_days is null or p_keep_days < 30 then raise exception 'keep at least 30 days' using errcode = '22023'; end if;
  v_cut := now() - make_interval(days => p_keep_days);
  delete from public.price_snapshots where shop_id = p_shop and taken_at < v_cut; get diagnostics n1 = row_count;
  delete from public.price_fetch_log where shop_id = p_shop and at < v_cut; get diagnostics n2 = row_count;
  n3 := 0;
  if private.is_developer() then
    delete from public.activity_log where shop_id = p_shop and at < v_cut; get diagnostics n3 = row_count;
  end if;
  delete from public.auth_events where at < v_cut; get diagnostics n4 = row_count;
  delete from public.client_sessions where seen_at < v_cut; get diagnostics n5 = row_count;
  delete from cron.job_run_details where end_time < v_cut; get diagnostics n6 = row_count;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_prune',
          jsonb_build_object('keep_days', p_keep_days, 'rows', n1 + n2 + n3 + n4 + n5 + n6));
  return jsonb_build_object('price_snapshots', n1, 'price_fetch_log', n2, 'activity_log', n3,
                            'auth_events', n4, 'client_sessions', n5, 'cron_runs', n6, 'total', n1 + n2 + n3 + n4 + n5 + n6);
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
  -- the change log is cleared by the developer only
  if private.is_developer() then
    delete from public.activity_log where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  end if;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_reset', jsonb_build_object('rows', n));
  return jsonb_build_object('total', n);
end $$;
