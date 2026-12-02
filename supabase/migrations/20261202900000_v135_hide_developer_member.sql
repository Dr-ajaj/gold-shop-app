-- v1.35 — the developer's member row stays out of the shop's staff list.
--
-- ALREADY APPLIED to the live project; recorded here so the migrations folder
-- matches the server.
--
-- * members_select: a member always sees his own row; owners / managers see
--   the shop's other rows EXCEPT any row whose e-mail is a developer e-mail
--   (private.is_developer_email), so the developer's row is hidden from the
--   owner's «الموظفون» list.
-- * members_guard_developer (before update or delete): a developer's member
--   row can only be changed or removed by the developer himself
--   (private.is_developer()); anyone else gets 42501 'not allowed'.

drop policy if exists members_select on public.members;
create policy members_select on public.members for select to authenticated using (
  (user_id = (select auth.uid()))
  or (private.has_role(shop_id, array['owner','manager']) and not private.is_developer_email(email))
);

create or replace function private.guard_developer_member() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_developer_email(old.email) and not private.is_developer() then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists members_guard_developer on public.members;
create trigger members_guard_developer before update or delete on public.members
  for each row execute function private.guard_developer_member();
