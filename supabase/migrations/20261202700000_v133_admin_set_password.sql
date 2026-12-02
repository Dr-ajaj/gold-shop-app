-- v1.3.3: the developer sets a new password for any account (owner, staff,
-- pending sign-up) when its owner forgot it or Supabase rate-limits the
-- reset e-mails. Developer panel only; owners / staff never see it.
--
-- * private.admin_set_password(p_user, p_password, p_confirm default false):
--   require_developer(); the password must be at least 6 characters
--   (22023 'weak_password'); stores a bcrypt hash in auth.users (the same
--   format GoTrue writes, so the user signs in with it normally); P0002 if
--   the account does not exist. p_confirm = true also confirms the e-mail.
--   The user's existing sessions / refresh tokens are revoked (best effort),
--   so a device holding the old login has to sign in again.
--   The password is never logged, stored in clear or returned.
--   Returns {user_id, email, confirmed}.
-- * E-mail confirmation on its own keeps using the existing
--   admin_confirm_email(p_email text) / admin_unconfirmed_users() (v1.2);
--   no second overload is added.
-- * public wrappers (security invoker), executable by authenticated only;
--   the developer check runs inside.
--
-- Old passwords cannot be read: auth.users holds only their hashes.
-- Nothing existing is changed. Not applied automatically.

create or replace function private.admin_set_password(p_user uuid, p_password text, p_confirm boolean default false)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare v_email text; v_confirmed boolean;
begin
  perform private.require_developer();
  if p_password is null or char_length(p_password) < 6 then
    raise exception 'weak_password' using errcode = '22023';
  end if;
  update auth.users
     set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
         email_confirmed_at = case when coalesce(p_confirm, false) then coalesce(email_confirmed_at, now()) else email_confirmed_at end,
         updated_at = now()
   where id = p_user
  returning lower(email), email_confirmed_at is not null into v_email, v_confirmed;
  if not found then raise exception 'user not found' using errcode = 'P0002'; end if;
  -- Sign the account out everywhere else (best effort: the auth schema's
  -- internals may differ between GoTrue versions).
  begin
    delete from auth.refresh_tokens where user_id = p_user::text;
  exception when others then null;
  end;
  begin
    delete from auth.sessions where user_id = p_user;
  exception when others then null;
  end;
  return jsonb_build_object('user_id', p_user, 'email', v_email, 'confirmed', v_confirmed);
end $$;

revoke execute on function private.admin_set_password(uuid, text, boolean) from public, anon;
grant execute on function private.admin_set_password(uuid, text, boolean) to authenticated;

create or replace function public.admin_set_password(p_user uuid, p_password text, p_confirm boolean default false) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.admin_set_password(p_user, p_password, p_confirm); $$;

revoke execute on function public.admin_set_password(uuid, text, boolean) from public, anon;
grant execute on function public.admin_set_password(uuid, text, boolean) to authenticated;
