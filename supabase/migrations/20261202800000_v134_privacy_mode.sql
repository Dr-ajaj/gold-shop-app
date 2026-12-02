-- «وضع الخصوصية»: the shop owner decides whether tech support (the
-- developer account) may see the shop's numbers in the app.
--
-- * shops.support_numbers_visible boolean not null default false
--   (false = the app shows ★★★ instead of every business number to the
--   developer account; owners and staff always see everything).
-- * private.guard_support_access(): a change of the column is refused
--   (42501) unless the caller is an active OWNER of that shop and not the
--   developer — the developer is refused even when he holds an owner row,
--   managers / staff are refused, and so is a caller without a JWT. A new
--   shop row always starts hidden (false).
-- * owner_set_support_access(p_shop, p_visible): owner-only RPC
--   (require_owner + not the developer); returns the stored value.
-- * access_status(): + 'support_numbers_visible' of the member's shop; for a
--   developer who is not a member, the shop he views (lowest customer_no,
--   same rule as active_theme). The app re-reads it every ~5 minutes with
--   the rest of access_status. Copied from 20261202500000_v131_presence.sql
--   (presence and every field kept), only the new field added.
--
-- Limitation: this hides numbers in the app only. Whoever owns the Supabase
-- project can still read the raw tables from the Supabase dashboard.
--
-- Nothing existing is deleted. Not applied automatically.

alter table public.shops add column if not exists support_numbers_visible boolean not null default false;

-- Only the shop's owner (never the developer) changes it.
create or replace function private.guard_support_access() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.support_numbers_visible := false; -- a new shop starts hidden
    return new;
  end if;
  if new.support_numbers_visible is distinct from old.support_numbers_visible
     and (private.is_developer() or not private.has_role(old.id, array['owner'])) then
    raise exception 'only the shop owner can change tech-support access' using errcode = '42501';
  end if;
  return new;
end $$;

drop trigger if exists shops_guard_support_access on public.shops;
create trigger shops_guard_support_access before insert or update on public.shops
  for each row execute function private.guard_support_access();

-- Owner: allow (true) / stop (false) tech support seeing the numbers.
create or replace function private.owner_set_support_access(p_shop uuid, p_visible boolean)
returns boolean language plpgsql volatile security definer set search_path = '' as $$
declare v boolean;
begin
  perform private.require_owner(p_shop);
  if private.is_developer() then raise exception 'not allowed' using errcode = '42501'; end if;
  if p_visible is null then raise exception 'bad value' using errcode = '22023'; end if;
  update public.shops set support_numbers_visible = p_visible where id = p_shop
  returning support_numbers_visible into v;
  return v;
end $$;

-- access_status (v1.3.1, presence) + support_numbers_visible.
create or replace function private.access_status()
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare m public.members; v_dev boolean := private.is_developer(); j public.join_requests; v_shop text; v_grace timestamptz; v_theme text;
  v_support boolean;
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  begin
    perform private.touch_presence();
  exception when others then
    null; -- never break access_status
  end;
  select * into m from public.members x where x.user_id = (select auth.uid())
    order by x.blocked_by_developer desc, x.active desc, x.created_at limit 1;
  if m.id is null then
    select * into j from public.join_requests x where x.user_id = (select auth.uid()) and x.approved_at is null;
    if j.user_id is not null then select s.name_ar into v_shop from public.shops s where s.id = j.shop_id; end if;
    if v_dev then
      select s.active_theme, s.support_numbers_visible into v_theme, v_support from public.shops s order by s.customer_no limit 1;
    end if;
  else
    select s.lock_grace_until into v_grace from public.shops s where s.id = m.shop_id and s.lock_grace_until > now();
    select s.active_theme, s.support_numbers_visible into v_theme, v_support from public.shops s where s.id = m.shop_id;
  end if;
  return jsonb_build_object(
    'developer', v_dev,
    'member', case when m.id is null then null else to_jsonb(m) end,
    'blocked', coalesce(m.blocked_by_developer, false),
    'blocked_reason', m.blocked_reason,
    'license', case when m.id is null then null else private.license_json(m.shop_id) end,
    'today', (now() at time zone 'Asia/Damascus')::date,
    'lock_grace_until', v_grace,
    'active_theme', v_theme,
    'support_numbers_visible', coalesce(v_support, false),
    'join_request', case when j.user_id is null then null else jsonb_build_object(
      'shop_name', v_shop, 'requested_at', j.requested_at, 'rejected', j.rejected_at is not null) end,
    'rejected', m.id is null and j.user_id is null
      and exists (select 1 from public.signup_rejections r where r.user_id = (select auth.uid())));
end $$;

-- Public wrapper: re-stated VOLATILE (as before) so PostgREST keeps the
-- POST call read-write.
create or replace function public.access_status() returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.access_status(); $$;

-- ---------- grants + public wrapper (security invoker) ----------
revoke execute on function private.owner_set_support_access(uuid, boolean) from public, anon;
grant execute on function private.owner_set_support_access(uuid, boolean) to authenticated;
revoke execute on function public.access_status() from public, anon;
grant execute on function public.access_status() to authenticated;

create or replace function public.owner_set_support_access(p_shop uuid, p_visible boolean) returns boolean
language sql volatile security invoker set search_path = '' as $$ select private.owner_set_support_access(p_shop, p_visible); $$;

revoke execute on function public.owner_set_support_access(uuid, boolean) from public, anon;
grant execute on function public.owner_set_support_access(uuid, boolean) to authenticated;
