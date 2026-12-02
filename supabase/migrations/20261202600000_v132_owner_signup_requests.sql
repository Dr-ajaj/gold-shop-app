-- v1.3.2: the owner sees new sign-ups in الموظفون → «طلبات الانضمام».
--
-- Until now a confirmed account without a membership only showed up in the
-- developer's pending list; the owner saw only people who redeemed his
-- invite code. Each customer project has exactly one shop, so every such
-- account is a candidate for that shop.
--
-- * private.signup_candidate_email(p_shop, p_user): the lower-cased e-mail of
--   an account the owner of p_shop may take in without a code, else null:
--   e-mail confirmed (an unconfirmed address proves nothing — anyone can type
--   someone else's), not the developer, not a member of any shop (by user id
--   or e-mail), not rejected by the developer (signup_rejections), no
--   rejected join request for this shop, and no open code request for
--   another shop. Internal: not executable by anon / authenticated.
-- * owner_join_requests(p_shop): the existing code requests (source 'code')
--   plus every candidate above (source 'signup', requested_at = sign-up
--   time). Same JSON items as before (user_id, email, requested_at) + source.
-- * owner_approve_request: a 'signup' item has no join_requests row yet; it
--   is created on the fly after re-checking the candidate, then approval
--   runs exactly as before (roles manager / sales / viewer only).
-- * owner_reject_request: same; the row is created / updated with
--   rejected_at for this shop, so it leaves the owner's list. The developer's
--   pending list (admin_pending_users) is unchanged.
--
-- Signatures and return types are unchanged (installed 1.3.0 / 1.3.1 apps
-- call these RPCs). Nothing existing is deleted. Not applied automatically.

create or replace function private.signup_candidate_email(p_shop uuid, p_user uuid)
returns text language sql stable security definer set search_path = '' as $$
  select lower(u.email)
  from auth.users u
  where u.id = p_user
    and p_shop is not null
    and u.email is not null and u.email_confirmed_at is not null
    and not private.is_developer_email(u.email)
    and not exists (select 1 from public.members m where m.user_id = u.id or lower(m.email) = lower(u.email))
    and not exists (select 1 from public.signup_rejections r where r.user_id = u.id)
    and not exists (select 1 from public.join_requests j where j.user_id = u.id
      and ((j.shop_id = p_shop and j.rejected_at is not null and j.approved_at is null)
        or (j.shop_id <> p_shop and j.approved_at is null and j.rejected_at is null)));
$$;

-- Open requests of the owner's shop (newest first): code requests + sign-ups.
create or replace function private.owner_join_requests(p_shop uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_owner(p_shop);
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', x.user_id, 'email', x.email,
        'requested_at', x.requested_at, 'source', x.source) order by x.requested_at desc)
    from (
      select j.user_id, j.email, j.requested_at, 'code'::text as source
      from public.join_requests j
      where j.shop_id = p_shop and j.approved_at is null and j.rejected_at is null
        and not exists (select 1 from public.members m where m.user_id = j.user_id)
      union all
      select u.id, lower(u.email), u.created_at, 'signup'::text
      from auth.users u
      where u.email is not null and u.email_confirmed_at is not null
        and not exists (select 1 from public.join_requests j where j.user_id = u.id
          and j.shop_id = p_shop and j.approved_at is null and j.rejected_at is null)
        and private.signup_candidate_email(p_shop, u.id) is not null
    ) x), '[]'::jsonb);
end $$;

-- Owner approves: member of his shop with a staff role (never owner).
create or replace function private.owner_approve_request(p_shop uuid, p_user uuid, p_role text, p_access_until date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare j public.join_requests; r public.members; v_email text;
begin
  perform private.require_owner(p_shop);
  if p_role is null or p_role not in ('manager','sales','viewer') then raise exception 'not allowed' using errcode = '42501'; end if;
  select * into j from public.join_requests x
    where x.user_id = p_user and x.shop_id = p_shop and x.approved_at is null and x.rejected_at is null for update;
  if j.user_id is null then
    -- A 'signup' item: create the request now, after re-checking the account.
    v_email := private.signup_candidate_email(p_shop, p_user);
    if v_email is null then raise exception 'request not found' using errcode = 'P0002'; end if;
    insert into public.join_requests (user_id, email, shop_id, code)
    values (p_user, v_email, p_shop, null)
    on conflict (user_id) do update set email = excluded.email, shop_id = excluded.shop_id, code = null,
      requested_at = now(), approved_at = null, rejected_at = null, decided_by = null
    returning * into j;
  end if;
  if private.is_developer_email(j.email) then raise exception 'not allowed' using errcode = '42501'; end if;
  -- Already invited by e-mail: link that row instead of a duplicate.
  update public.members set user_id = p_user, role = p_role, access_until = p_access_until, active = true
    where shop_id = p_shop and lower(email) = j.email and user_id is null and not blocked_by_developer
    returning * into r;
  if r.id is null then
    insert into public.members (shop_id, user_id, email, role, active, added_by, access_until)
    values (p_shop, p_user, j.email, p_role, true, (select auth.uid()), p_access_until)
    returning * into r;
  end if;
  update public.join_requests set approved_at = now(), decided_by = (select auth.uid()) where user_id = p_user;
  return to_jsonb(r);
end $$;

create or replace function private.owner_reject_request(p_shop uuid, p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_email text;
begin
  perform private.require_owner(p_shop);
  update public.join_requests set rejected_at = now(), decided_by = (select auth.uid())
    where user_id = p_user and shop_id = p_shop and approved_at is null and rejected_at is null;
  if found then return; end if;
  -- A 'signup' item: record the rejection for this shop.
  v_email := private.signup_candidate_email(p_shop, p_user);
  if v_email is null then raise exception 'request not found' using errcode = 'P0002'; end if;
  insert into public.join_requests (user_id, email, shop_id, code, rejected_at, decided_by)
  values (p_user, v_email, p_shop, null, now(), (select auth.uid()))
  on conflict (user_id) do update set email = excluded.email, shop_id = excluded.shop_id, code = null,
    requested_at = now(), approved_at = null, rejected_at = excluded.rejected_at, decided_by = excluded.decided_by;
end $$;

-- ---------- grants (public wrappers are unchanged) ----------
revoke execute on function private.signup_candidate_email(uuid, uuid) from public, anon, authenticated;
revoke execute on function private.owner_join_requests(uuid), private.owner_approve_request(uuid, uuid, text, date),
  private.owner_reject_request(uuid, uuid) from public, anon;
grant execute on function private.owner_join_requests(uuid), private.owner_approve_request(uuid, uuid, text, date),
  private.owner_reject_request(uuid, uuid) to authenticated;
