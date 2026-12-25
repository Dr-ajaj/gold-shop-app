-- v172: the owner can bring back a deleted record from «سجل النشاط» for three
-- days after it was deleted; after that it cannot be restored from the app.
-- Safe to run twice. Not applied automatically. Needs v166.

-- The log line of a mark-as-deleted now says what was deleted.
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
      v_action := 'delete'; v_details := v_details || jsonb_build_object('soft', true, 'row', r);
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

create or replace function private.restore_deleted(p_shop uuid, p_log uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.activity_log; v_gone timestamptz; v_customer uuid; t0 timestamptz; v_col boolean;
begin
  if not (private.has_role(p_shop, array['owner']) or private.is_developer()) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into l from public.activity_log where id = p_log and shop_id = p_shop and action = 'delete';
  if not found or l.entity_id is null or l.entity is null
     or l.entity not in ('sales','purchases','expenses','customers','customer_debts','debt_payments','cash_closes') then
    raise exception 'nothing to restore' using errcode = 'P0002';
  end if;
  execute format('select deleted_at from public.%I where id = $1 and shop_id = $2 for update', l.entity)
    into v_gone using l.entity_id, p_shop;
  if v_gone is null then raise exception 'nothing to restore' using errcode = 'P0002'; end if;
  if v_gone < now() - interval '3 days' then raise exception 'too late to restore' using errcode = 'GS412'; end if;

  if l.entity = 'customers' then
    -- What was deleted with the customer comes back with them.
    t0 := v_gone - interval '2 minutes';
    update public.customers      set deleted_at = null where id = l.entity_id and shop_id = p_shop;
    update public.sales          set deleted_at = null where shop_id = p_shop and customer_id = l.entity_id and deleted_at between t0 and v_gone;
    update public.purchases      set deleted_at = null where shop_id = p_shop and customer_id = l.entity_id and deleted_at between t0 and v_gone;
    update public.customer_debts set deleted_at = null where shop_id = p_shop and customer_id = l.entity_id and deleted_at between t0 and v_gone;
    update public.debt_payments d set deleted_at = null
     where d.shop_id = p_shop and d.deleted_at between t0 and v_gone
       and (d.customer_id = l.entity_id or d.sale_id in (select s.id from public.sales s where s.shop_id = p_shop and s.customer_id = l.entity_id));
    return;
  end if;

  -- A record never comes back under a customer who is still deleted.
  select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = l.entity and column_name = 'customer_id') into v_col;
  if v_col then
    execute format('select customer_id from public.%I where id = $1', l.entity) into v_customer using l.entity_id;
    if exists (select 1 from public.customers c where c.id = v_customer and c.deleted_at is not null) then
      raise exception 'restore the customer first' using errcode = 'GS413';
    end if;
  end if;
  execute format('update public.%I set deleted_at = null where id = $1 and shop_id = $2', l.entity) using l.entity_id, p_shop;
end $$;
create or replace function public.restore_deleted(p_shop uuid, p_log uuid) returns void
language sql security invoker set search_path = '' as $$ select private.restore_deleted(p_shop, p_log); $$;
revoke execute on function private.restore_deleted(uuid, uuid), public.restore_deleted(uuid, uuid) from public, anon;
grant execute on function private.restore_deleted(uuid, uuid), public.restore_deleted(uuid, uuid) to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 172 $$;
