-- v1.1 (follow-up to admin_license): owner-role cap, developer e-mail confirmation.
--
-- * Only the developer can grant the owner role; shop owners add manager/sales/viewer.
-- * Developer can confirm a sign-up's e-mail; the existing auth.users trigger
--   (on_auth_user_link_member) then links the pending member row.
-- * No member seat limit (owner decision).
-- No client path creates shops (no insert policy on shops) or self-grants
-- membership (members_insert/update need an active owner of that shop).

create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active, 'note', s.license_note,
    'members_used', (select count(*) from public.members m where m.shop_id = s.id and m.active and not m.blocked_by_developer))
  from public.shops s where s.id = p_shop;
$$;

create or replace function private.guard_member_limits() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_developer() then return new; end if;
  if new.role = 'owner' and (tg_op = 'INSERT' or old.role <> 'owner') then
    raise exception 'only the developer can grant the owner role' using errcode = '42501';
  end if;
  return new;
end $$;
create trigger members_guard_limits before insert or update on public.members
  for each row execute function private.guard_member_limits();

-- Sign-ups whose e-mail is not confirmed yet (newest first).
create or replace function private.admin_unconfirmed_users()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(x order by x.created_at desc) from (
    select u.id, u.email, u.created_at,
      (select m.shop_id from public.members m where lower(m.email) = lower(u.email) limit 1) as member_shop_id
    from auth.users u
    where u.email_confirmed_at is null and u.email is not null
    order by u.created_at desc limit 200) x), '[]'::jsonb);
end $$;

create or replace function private.admin_confirm_email(p_email text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_n integer;
begin
  perform private.require_developer();
  update auth.users set email_confirmed_at = now()
    where lower(email) = lower(trim(p_email)) and email_confirmed_at is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'no unconfirmed user with that e-mail' using errcode = 'P0002'; end if;
  return jsonb_build_object('confirmed', v_n,
    'linked', exists (select 1 from public.members m where lower(m.email) = lower(trim(p_email)) and m.user_id is not null));
end $$;

grant execute on function private.guard_member_limits(), private.admin_unconfirmed_users(), private.admin_confirm_email(text) to authenticated;

create or replace function public.admin_unconfirmed_users() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_unconfirmed_users(); $$;
create or replace function public.admin_confirm_email(p_email text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_confirm_email(p_email); $$;
revoke execute on function public.admin_unconfirmed_users(), public.admin_confirm_email(text) from public, anon;
grant execute on function public.admin_unconfirmed_users(), public.admin_confirm_email(text) to authenticated;
