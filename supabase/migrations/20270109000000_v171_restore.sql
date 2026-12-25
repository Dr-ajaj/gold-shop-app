-- v171 (v165 on the Saudi base): put a shop's data back on a new server (REFERENCE §49).
--
-- restore_shop(shop, data): the owner of a shop that holds nothing yet sends
-- the content of the encrypted copy, already as server rows. All of it goes
-- in or none of it does, exactly as it was: dates, deleted and returned
-- marks and piece numbers stay, and nothing is written in the activity log.
-- A shop that already holds anything is refused, so this can never write
-- over a running shop.
--
-- data = {"rows": {"<table>": [row, ...]}, "people": {"<old user id>": "<e-mail>"}}
-- `people` turns the old user ids into this server's, for whoever already has
-- an account in the shop; the others keep their old id.
--
-- Only ever used on a new server: a shop that already runs is never empty.
-- A table this server does not have (the Saudi ones) is passed over when the
-- copy holds nothing for it, and refused when it does.

create or replace function private.restore_tables() returns text[]
language sql immutable set search_path = '' as $$
  -- parents before children
  select array['customers','customer_debts','sales','sale_payments','debt_payments','purchases','expenses','cash_closes',
    'stock_opening','scrap_purchases','workshops','workshop_moves','shop_orders','display_pieces','sale_drafts','shop_settings'];
$$;

create or replace function private.restore_shop(p_shop uuid, p_data jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  t text; v_rows jsonb; v_ids jsonb; v_bad text; v_cols text; v_vals text; v_conflict text; n integer; v_out jsonb := '{}'; v_rev bigint;
  v_tables text[] := private.restore_tables();
begin
  perform private.require_owner(p_shop);
  if not private.client_build_ok() then
    raise exception 'update required' using errcode = 'GS426';
  end if;
  if jsonb_typeof(p_data -> 'rows') is distinct from 'object' then
    raise exception 'nothing to restore' using errcode = '22023';
  end if;
  select string_agg(k, ', ') into v_bad from jsonb_object_keys(p_data -> 'rows') k where k <> all (v_tables);
  if v_bad is not null then
    raise exception 'unknown tables: %', v_bad using errcode = '22023';
  end if;

  -- One restore at a time, and nothing may slip in while it runs.
  perform 1 from public.shops where id = p_shop for update;
  select string_agg(x, ', ') into v_bad from unnest(v_tables) x
  where to_regclass('public.' || x) is null
    and case when jsonb_typeof(p_data -> 'rows' -> x) = 'array' then jsonb_array_length(p_data -> 'rows' -> x) > 0 else false end;
  if v_bad is not null then
    raise exception 'unknown tables: %', v_bad using errcode = '22023';
  end if;
  select array_agg(x order by o) into v_tables from unnest(v_tables) with ordinality u(x, o) where to_regclass('public.' || x) is not null;
  foreach t in array v_tables loop
    execute format('alter table public.%I disable trigger user', t);
  end loop;
  foreach t in array v_tables loop
    if t = 'shop_settings' then continue; end if;
    execute format('select count(*) from public.%I where shop_id = $1%s', t, case when t = 'stock_opening' then ' and grams <> 0' else '' end)
      into n using p_shop;
    if n > 0 then
      raise exception 'the shop already holds data (%)', t using errcode = 'GS409';
    end if;
  end loop;

  select coalesce(jsonb_object_agg(p.key, m.user_id), '{}') into v_ids
  from jsonb_each_text(coalesce(p_data -> 'people', '{}')) p
  join public.members m on m.shop_id = p_shop and m.user_id is not null and lower(m.email) = lower(p.value);

  foreach t in array v_tables loop
    v_rows := coalesce(p_data -> 'rows' -> t, '[]');
    if jsonb_typeof(v_rows) <> 'array' then raise exception '% is not a list', t using errcode = '22023'; end if;
    if jsonb_array_length(v_rows) > 0 then
      select jsonb_agg(r || jsonb_build_object('shop_id', p_shop) || coalesce((
          select jsonb_object_agg(c, v_ids -> (r ->> c)) from unnest(array['created_by','updated_by','closed_by']) c where v_ids ? (r ->> c)), '{}'))
        into v_rows from jsonb_array_elements(v_rows) r;
      -- A column this server does not have would be lost in silence: refuse instead.
      with k as (select distinct k from jsonb_array_elements(v_rows) r, jsonb_object_keys(r) k),
           c as (select a.attname::text as col, a.attnotnull, pg_get_expr(d.adbin, d.adrelid) as def
                 from pg_catalog.pg_attribute a left join pg_catalog.pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
                 where a.attrelid = format('public.%I', t)::regclass and a.attnum > 0 and not a.attisdropped)
      select string_agg(k.k, ', ') filter (where c.col is null),
             string_agg(quote_ident(c.col), ', ' order by c.col),
             string_agg(case when c.attnotnull and c.def is not null then 'coalesce(x.' || quote_ident(c.col) || ', ' || c.def || ')' else 'x.' || quote_ident(c.col) end, ', ' order by c.col)
        into v_bad, v_cols, v_vals from k left join c on c.col = k.k;
      if v_bad is not null then
        raise exception 'unknown columns of %: %', t, v_bad using errcode = '22023';
      end if;
      v_conflict := case t when 'stock_opening' then ' on conflict (shop_id, karat) do update set grams = excluded.grams'
                           when 'shop_settings' then ' on conflict (shop_id, key) do update set value = excluded.value' else '' end;
      execute format('insert into public.%I (%s) select %s from jsonb_populate_recordset(null::public.%I, $1) x%s', t, v_cols, v_vals, t, v_conflict)
        using v_rows;
    end if;
    execute format('select count(*) from public.%I where shop_id = $1', t) into n using p_shop;
    if t not in ('stock_opening', 'shop_settings') and n <> jsonb_array_length(v_rows) then
      raise exception '%: % rows of %', t, n, jsonb_array_length(v_rows);
    end if;
    v_out := v_out || jsonb_build_object(t, n);
  end loop;

  foreach t in array v_tables loop
    execute format('alter table public.%I enable trigger user', t);
  end loop;
  -- The triggers were off, so tell the other devices what came back (v169).
  if to_regclass('private.sync_changes') is not null then
    insert into private.sync_state as st (shop_id, rev) values (p_shop, 1)
      on conflict (shop_id) do update set rev = st.rev + 1 returning st.rev into v_rev;
    foreach t in array v_tables loop
      continue when t = 'sale_payments'; -- read with their sale
      execute format('insert into private.sync_changes (shop_id, tbl, row_id, rev) select distinct $1, %L, %s, $2 from public.%I where shop_id = $1
          on conflict (shop_id, tbl, row_id) do update set rev = excluded.rev',
        t, case when t in ('shop_settings', 'stock_opening') then quote_literal('00000000-0000-0000-0000-000000000000') || '::uuid' else 'id' end, t)
        using p_shop, v_rev;
    end loop;
  end if;
  return v_out;
end $$;

create or replace function public.restore_shop(p_shop uuid, p_data jsonb) returns jsonb
language sql security invoker set search_path = '' as $$ select private.restore_shop(p_shop, p_data); $$;

revoke execute on function private.restore_tables(), private.restore_shop(uuid, jsonb), public.restore_shop(uuid, jsonb) from public, anon;
grant execute on function private.restore_shop(uuid, jsonb), public.restore_shop(uuid, jsonb) to authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 171 $$;
