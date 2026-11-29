-- Helper functions (security definer, stable) live in a private, non-API schema.
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;

create or replace function private.is_member(p_shop uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active);
$$;

create or replace function private.has_role(p_shop uuid, p_roles text[])
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.members m
    where m.shop_id = p_shop and m.user_id = (select auth.uid()) and m.active
      and m.role = any (p_roles));
$$;

-- "today" in the shop's timezone (Damascus)
create or replace function private.is_today(p_ts timestamptz)
returns boolean language sql stable set search_path = '' as $$
  select (p_ts at time zone 'Asia/Damascus')::date = (now() at time zone 'Asia/Damascus')::date;
$$;

revoke execute on all functions in schema private from public, anon;
grant execute on all functions in schema private to authenticated;

-- Stamp created_by / updated_by / updated_at (cannot be spoofed by clients)
create or replace function private.stamp() returns trigger
language plpgsql set search_path = '' as $$
declare r jsonb := to_jsonb(new); u uuid := (select auth.uid());
begin
  if tg_op = 'INSERT' then
    if u is not null then new.created_by := u; end if;
    new.created_at := coalesce(new.created_at, now());
  else
    if r ? 'updated_at' then
      new.updated_at := now();
      new.updated_by := u;
    end if;
  end if;
  return new;
end $$;

create trigger sales_stamp before insert or update on public.sales
  for each row execute function private.stamp();
create trigger purchases_stamp before insert or update on public.purchases
  for each row execute function private.stamp();
create trigger customers_stamp before insert on public.customers
  for each row execute function private.stamp();
create trigger expenses_stamp before insert on public.expenses
  for each row execute function private.stamp();
create trigger debt_payments_stamp before insert on public.debt_payments
  for each row execute function private.stamp();

create or replace function private.stamp_closed_by() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (select auth.uid()) is not null then new.closed_by := (select auth.uid()); end if;
  return new;
end $$;
create trigger cash_closes_stamp before insert on public.cash_closes
  for each row execute function private.stamp_closed_by();

-- Invite flow: link members.user_id by confirmed e-mail match.
create or replace function private.link_member_on_write() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.user_id is null then
    select u.id into new.user_id from auth.users u
      where lower(u.email) = lower(new.email) and u.email_confirmed_at is not null
      limit 1;
  end if;
  if tg_op = 'INSERT' and new.added_by is null then new.added_by := (select auth.uid()); end if;
  return new;
end $$;
create trigger members_link before insert or update of email on public.members
  for each row execute function private.link_member_on_write();

create or replace function private.link_member_on_signin() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.email is not null and new.email_confirmed_at is not null then
    update public.members set user_id = new.id
      where user_id is null and lower(email) = lower(new.email);
  end if;
  return new;
end $$;
create trigger on_auth_user_link_member
  after insert or update of email_confirmed_at, email on auth.users
  for each row execute function private.link_member_on_signin();

-- Never leave a shop without an active owner
create or replace function private.guard_last_owner() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if pg_trigger_depth() > 1 then return coalesce(new, old); end if;
  if old.role = 'owner' and old.active
     and (tg_op = 'DELETE' or new.role <> 'owner' or not new.active)
     and not exists (select 1 from public.members m
        where m.shop_id = old.shop_id and m.id <> old.id and m.role = 'owner' and m.active) then
    raise exception 'cannot remove the last active owner';
  end if;
  return coalesce(new, old);
end $$;
create trigger members_guard_owner before update or delete on public.members
  for each row execute function private.guard_last_owner();

-- Activity log
create or replace function private.log_activity() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  r jsonb; o jsonb; v_action text; v_details jsonb;
begin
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

create trigger sales_log after insert or update or delete on public.sales
  for each row execute function private.log_activity();
create trigger purchases_log after insert or update or delete on public.purchases
  for each row execute function private.log_activity();
create trigger customers_log after insert or update or delete on public.customers
  for each row execute function private.log_activity();
create trigger expenses_log after insert or update or delete on public.expenses
  for each row execute function private.log_activity();
create trigger members_log after insert or update or delete on public.members
  for each row execute function private.log_activity();
