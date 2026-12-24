-- v161: once the developer turns on the second sign-in code (TOTP) on this
-- server, the password alone no longer gives developer rights. Nothing changes
-- for anyone until a code is turned on, and nothing changes for shop members.

-- True when this session passed the second code, or the account has none.
create or replace function private.second_code_ok()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select auth.jwt()) ->> 'aal', 'aal1') = 'aal2'
    or not exists (select 1 from auth.mfa_factors f
                   where f.user_id = (select auth.uid()) and f.status::text = 'verified');
$$;
revoke execute on function private.second_code_ok() from public, anon;
grant execute on function private.second_code_ok() to authenticated;

create or replace function private.is_developer()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users u join public.developers d on d.email = lower(u.email)
    where u.id = (select auth.uid()) and u.email_confirmed_at is not null)
    and private.second_code_ok();
$$;
