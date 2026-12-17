-- v151 «حسابات غير مؤكدة» for the shop owner (decision 2026-12-17).
--
-- Until now only the developer could confirm a sign-up whose e-mail was never
-- confirmed (admin_unconfirmed_users / admin_confirm_email, لوحة المطوّر).
-- Now the owner of the shop can do it from الموظفون, and picks the role in
-- the same step: manager / sales / viewer only. The owner role stays the
-- developer's (from the hub / لوحة المطوّر); this is checked here and by the
-- existing members_guard_limits trigger, not only hidden in the app.
--
-- Behind a switch like every new feature (REFERENCE §26):
--   public.features 'staff_confirm' «تأكيد حسابات الموظفين»: released, open
--   on the full plan, closed on basic; the hub can open / close it per shop.
--   Shops that exist when this runs get it 'on' (first run only).
--
-- * private.owner_confirm_candidate(p_shop, p_user): the lower-cased e-mail of
--   an unconfirmed account the owner of p_shop may confirm, else null: e-mail
--   NOT confirmed, not the developer, not a member of another shop, not an
--   owner row of this shop (those are the developer's), not rejected by the
--   developer, no rejected request for this shop, no open request for another
--   shop. Internal.
-- * owner_unconfirmed_accounts(p_shop): those accounts, newest first:
--   user_id, email, created_at, member_id / member_role when the owner already
--   added that e-mail (the app pre-selects that role).
-- * owner_confirm_account(p_shop, p_user, p_role, p_access_until): confirms
--   the e-mail, then links / updates the member row of this shop with the role
--   (or adds one). The staff limit trigger (v148) still applies; on any error
--   nothing is confirmed.
--
-- Note: an unconfirmed e-mail proves nothing (anyone can sign up with someone
-- else's address). The app tells the owner to confirm only someone he knows.
--
-- Needs v145 (features) and v148. Nothing existing is changed or deleted.
-- Safe to run twice. Not applied automatically.

-- ---------- switch (first run opens it for the shops that exist) ----------
do $$
declare v_first boolean := not exists (select 1 from public.features where key = 'staff_confirm');
begin
  insert into public.features (key, title_ar, released, full_plan, sort)
  values ('staff_confirm', 'تأكيد حسابات الموظفين', true, true, 80)
  on conflict (key) do nothing;
  if v_first then
    insert into public.shop_features (shop_id, feature, state, note, updated_by)
    select s.id, 'staff_confirm', 'on', 'انفتح مع v151', 'v151'
    from public.shops s
    on conflict (shop_id, feature) do nothing;
  end if;
end $$;

-- ---------- helpers ----------
create or replace function private.owner_confirm_candidate(p_shop uuid, p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select lower(u.email)
  from auth.users u
  where u.id = p_user
    and p_shop is not null
    and u.email is not null and u.email_confirmed_at is null
    and not private.is_developer_email(u.email)
    and not exists (select 1 from public.members m
      where (m.user_id = u.id or lower(m.email) = lower(u.email))
        and (m.shop_id <> p_shop or m.role = 'owner'))
    and not exists (select 1 from public.signup_rejections r where r.user_id = u.id)
    and not exists (select 1 from public.join_requests j where j.user_id = u.id
      and ((j.shop_id = p_shop and j.rejected_at is not null and j.approved_at is null)
        or (j.shop_id <> p_shop and j.approved_at is null and j.rejected_at is null)));
$$;

create or replace function private.require_staff_confirm(p_shop uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_owner(p_shop);
  if not private.feature_open(p_shop, 'staff_confirm') then
    raise exception 'feature closed' using errcode = '42501';
  end if;
end $$;

-- ---------- owner ----------
create or replace function private.owner_unconfirmed_accounts(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_staff_confirm(p_shop);
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.id, 'email', x.email,
        'created_at', x.created_at, 'member_id', x.member_id, 'member_role', x.member_role)
      order by x.created_at desc)
    from (
      select u.id, lower(u.email) as email, u.created_at,
        (select m.id from public.members m where m.shop_id = p_shop and lower(m.email) = lower(u.email)
          order by m.created_at limit 1) as member_id,
        (select m.role from public.members m where m.shop_id = p_shop and lower(m.email) = lower(u.email)
          order by m.created_at limit 1) as member_role
      from auth.users u
      where u.email is not null and u.email_confirmed_at is null
        and private.owner_confirm_candidate(p_shop, u.id) is not null
      order by u.created_at desc
      limit 200) x), '[]'::jsonb);
end $$;

create or replace function private.owner_confirm_account(p_shop uuid, p_user uuid, p_role text, p_access_until date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_email text; r public.members;
begin
  perform private.require_staff_confirm(p_shop);
  if p_role is null or p_role not in ('manager', 'sales', 'viewer') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  v_email := private.owner_confirm_candidate(p_shop, p_user);
  if v_email is null then raise exception 'account not found' using errcode = 'P0002'; end if;

  update auth.users set email_confirmed_at = now()
    where id = p_user and email_confirmed_at is null;
  -- on_auth_user_link_member has linked a row added by e-mail (user_id set).
  update public.members set user_id = p_user, role = p_role, access_until = p_access_until, active = true
    where id = (select m.id from public.members m
      where m.shop_id = p_shop and (m.user_id = p_user or lower(m.email) = v_email)
        and m.role <> 'owner' and not m.blocked_by_developer
      order by m.created_at limit 1)
    returning * into r;
  if r.id is null then
    if exists (select 1 from public.members m where m.shop_id = p_shop
        and (m.user_id = p_user or lower(m.email) = v_email)) then
      -- e.g. blocked by the developer: confirming must not lift that.
      raise exception 'not allowed' using errcode = '42501';
    end if;
    insert into public.members (shop_id, user_id, email, role, active, added_by, access_until)
    values (p_shop, p_user, v_email, p_role, true, (select auth.uid()), p_access_until)
    returning * into r;
  end if;
  -- An open code request of this account is now answered.
  update public.join_requests set approved_at = now(), decided_by = (select auth.uid())
    where user_id = p_user and shop_id = p_shop and approved_at is null and rejected_at is null;
  return to_jsonb(r);
end $$;

-- ---------- grants + public wrappers (security invoker) ----------
create or replace function public.owner_unconfirmed_accounts(p_shop uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.owner_unconfirmed_accounts(p_shop); $$;
create or replace function public.owner_confirm_account(p_shop uuid, p_user uuid, p_role text, p_access_until date default null)
returns jsonb language sql security invoker set search_path = '' as $$
  select private.owner_confirm_account(p_shop, p_user, p_role, p_access_until); $$;

revoke execute on function private.owner_confirm_candidate(uuid, uuid) from public, anon, authenticated;
revoke execute on function private.require_staff_confirm(uuid), private.owner_unconfirmed_accounts(uuid),
  private.owner_confirm_account(uuid, uuid, text, date),
  public.owner_unconfirmed_accounts(uuid), public.owner_confirm_account(uuid, uuid, text, date) from public, anon;
grant execute on function private.require_staff_confirm(uuid), private.owner_unconfirmed_accounts(uuid),
  private.owner_confirm_account(uuid, uuid, text, date),
  public.owner_unconfirmed_accounts(uuid), public.owner_confirm_account(uuid, uuid, text, date) to authenticated;
