-- v1.2.1: sign-ups waiting for the developer's approval («بانتظار الموافقة»).
-- Developer-only RPCs (security definer + private.require_developer()).

create table if not exists public.signup_rejections (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text,
  rejected_at timestamptz not null default now(),
  rejected_by uuid
);
alter table public.signup_rejections enable row level security;
revoke all on public.signup_rejections from anon, authenticated;
-- No policies: read/written only through the RPCs below.

-- Confirmed accounts with no membership in any shop (by user_id or e-mail), not a developer, not rejected.
create or replace function private.admin_pending_users()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(x order by x.created_at desc) from (
    select u.id, u.email, u.created_at, (u.email_confirmed_at is not null) as confirmed
    from auth.users u
    where u.email is not null and u.email_confirmed_at is not null
      and not private.is_developer_email(u.email)
      and not exists (select 1 from public.members m where m.user_id = u.id or lower(m.email) = lower(u.email))
      and not exists (select 1 from public.signup_rejections r where r.user_id = u.id)
    order by u.created_at desc limit 200) x), '[]'::jsonb);
end $$;

create or replace function private.admin_approve_user(p_user uuid, p_shop uuid, p_role text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_email text; r public.members;
begin
  perform private.require_developer();
  if p_role not in ('owner','manager','sales','viewer') then raise exception 'bad role' using errcode = '22023'; end if;
  if not exists (select 1 from public.shops s where s.id = p_shop) then raise exception 'shop not found' using errcode = 'P0002'; end if;
  select lower(email) into v_email from auth.users where id = p_user and email_confirmed_at is not null;
  if v_email is null then raise exception 'user not found or e-mail not confirmed' using errcode = 'P0002'; end if;
  if private.is_developer_email(v_email) then raise exception 'reserved e-mail' using errcode = '42501'; end if;
  delete from public.signup_rejections where user_id = p_user;
  insert into public.members (shop_id, user_id, email, role, active, added_by)
  values (p_shop, p_user, v_email, p_role, true, (select auth.uid()))
  returning * into r;
  return to_jsonb(r);
end $$;

create or replace function private.admin_reject_user(p_user uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_developer();
  insert into public.signup_rejections (user_id, email, rejected_by)
  select u.id, u.email, (select auth.uid()) from auth.users u where u.id = p_user
  on conflict (user_id) do update set rejected_at = now(), rejected_by = excluded.rejected_by;
  if not found then raise exception 'user not found' using errcode = 'P0002'; end if;
end $$;

revoke execute on function private.admin_pending_users(), private.admin_approve_user(uuid, uuid, text), private.admin_reject_user(uuid) from public, anon;
grant execute on function private.admin_pending_users(), private.admin_approve_user(uuid, uuid, text), private.admin_reject_user(uuid) to authenticated;

create or replace function public.admin_pending_users() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_pending_users(); $$;
create or replace function public.admin_approve_user(p_user uuid, p_shop uuid, p_role text) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_approve_user(p_user, p_shop, p_role); $$;
create or replace function public.admin_reject_user(p_user uuid) returns void
language sql security invoker set search_path = '' as $$ select private.admin_reject_user(p_user); $$;

revoke execute on function public.admin_pending_users(), public.admin_approve_user(uuid, uuid, text), public.admin_reject_user(uuid) from public, anon;
grant execute on function public.admin_pending_users(), public.admin_approve_user(uuid, uuid, text), public.admin_reject_user(uuid) to authenticated;
