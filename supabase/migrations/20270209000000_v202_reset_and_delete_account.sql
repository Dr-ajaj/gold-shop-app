-- v202 — «تصفير كامل» is the developer's alone, and «حذف الحساب» in the hub (2026-12-29).
--
-- The developer's ask: hide «تصفير كامل» from the shop's people, the owner
-- included, and keep it for himself (in the shop app and in «القاعدة»); and
-- a «حذف الحساب» button in «القاعدة» for one member of a shop.
--
-- * storage_reset(shop, confirm): same body as v188, but only the developer
--   may call it (was owner or developer). An owner calling it, even directly,
--   gets 42501. Hub employees still have no way to it (not in staff_acts).
-- * admin_delete_member_account(member): developer only. Deletes the member
--   row (its chats, sessions and branch rows go with it, as before) and the
--   sign-in account in auth.users when that account is not in any other
--   shop. Refuses: the developer's own account and any developer / hidden
--   e-mail (42501 hint own_account / developer_account), the shop's last
--   active owner while no other active owner exists (22023 hint last_owner),
--   a member that is not there (P0002). Writes one line in the shop's
--   activity_log (entity 'account'). Not in private.staff_acts: the
--   developer's alone, as v195's admin_set_member_access.
-- * server_version() = 202.
--
-- Deletes no data on install. Safe to run twice. Not applied automatically.
-- For gold-saudi after v201.

-- ---------------------------------------------------------------- 1. full reset: the developer only

create or replace function private.storage_reset(p_shop uuid, p_confirm text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n int := 0; k int;
begin
  perform private.require_developer();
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
  -- the change log is cleared by the developer only (he is the only caller now)
  delete from public.activity_log where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_reset', jsonb_build_object('rows', n));
  return jsonb_build_object('total', n);
end $$;

-- ---------------------------------------------------------------- 2. delete one member's account

create or replace function private.admin_delete_member_account(p_member uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.members; v_uid uuid; v_auth boolean := false; v_other boolean := false;
begin
  perform private.require_developer();
  select * into m from public.members where id = p_member;
  if m.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  v_uid := coalesce(m.user_id, (select u.id from auth.users u where lower(u.email) = lower(m.email) limit 1));
  if v_uid is not distinct from (select auth.uid()) and v_uid is not null then
    raise exception 'own account' using errcode = '42501', hint = 'own_account';
  end if;
  if private.is_developer_email(m.email)
     or exists (select 1 from auth.users u where u.id = v_uid and private.is_developer_email(u.email)) then
    raise exception 'developer account' using errcode = '42501', hint = 'developer_account';
  end if;
  if m.role = 'owner' and m.active and not exists (
       select 1 from public.members o
        where o.shop_id = m.shop_id and o.id <> m.id and o.role = 'owner' and o.active) then
    raise exception 'last owner' using errcode = '22023', hint = 'last_owner';
  end if;

  delete from public.join_requests where shop_id = m.shop_id and (user_id = v_uid or lower(email) = lower(m.email));
  delete from public.members where id = m.id; -- members_log writes the row as it was

  -- The sign-in account goes only when no other shop on this server has it.
  v_other := exists (select 1 from public.members o where o.user_id = v_uid or lower(o.email) = lower(m.email));
  if v_uid is not null and not v_other then
    begin
      delete from auth.users where id = v_uid; -- identities, sessions and tokens go with it
      v_auth := found;
    exception when others then
      v_auth := false; -- the member row is gone either way; the account stays
    end;
  end if;

  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  values (m.shop_id, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'account', m.id,
          jsonb_build_object('email', m.email, 'role', m.role, 'account_deleted', v_auth));
  return jsonb_build_object('member_id', m.id, 'email', m.email, 'account_deleted', v_auth,
                            'other_shops', v_other);
end $$;

create or replace function public.admin_delete_member_account(p_member uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_delete_member_account(p_member); $$;

revoke execute on function private.admin_delete_member_account(uuid) from public, anon;
grant execute on function private.admin_delete_member_account(uuid) to authenticated;
revoke execute on function public.admin_delete_member_account(uuid) from public, anon;
grant execute on function public.admin_delete_member_account(uuid) to authenticated;

-- Neither is a hub employee's act (v186: «clearing» has no way in).
delete from private.staff_acts where fn in ('storage_reset', 'admin_delete_member_account');

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 202 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
