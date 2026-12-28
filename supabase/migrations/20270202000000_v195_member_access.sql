-- v195 (shop server, draft — NOT applied): the developer sets an end date and
-- a note on any member of a shop, the owner included (hub «مدة الدخول»).
--
-- Why: members.access_until (v1.1) already locks a member out after that day
-- for every role (private.is_member / has_role / log_auth_event all use
-- private.member_in_date), and guard_member_limits already lets the developer
-- (only) give an OWNER an end date. What was missing is a way for the hub to
-- write it: admin_save_member has no date parameter. Nothing existing changes.
--
-- * members.access_note text: short note shown in the hub (e.g. «تجربة»).
--   admin_members returns to_jsonb(m), so the hub reads it with no change.
-- * admin_set_member_access(p_member, p_until, p_note): developer only;
--   p_until null = open. Not added to private.staff_acts, so hub staff
--   (staff_call) are refused: it stays the developer's alone.
--
-- Apply on gold-saudi (or the server the shop uses) from SQL Editor, after
-- v193. Safe to run twice.

alter table public.members add column if not exists access_note text;

create or replace function private.admin_set_member_access(p_member uuid, p_until date, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.members;
begin
  perform private.require_developer();
  update public.members
     set access_until = p_until,
         access_note = nullif(left(trim(coalesce(p_note, '')), 200), '')
   where id = p_member
  returning * into r;
  if r.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  return to_jsonb(r);
end $$;

revoke execute on function private.admin_set_member_access(uuid, date, text) from public, anon;
grant execute on function private.admin_set_member_access(uuid, date, text) to authenticated;

create or replace function public.admin_set_member_access(p_member uuid, p_until date default null, p_note text default null)
returns jsonb language sql security invoker set search_path = '' as $$
  select private.admin_set_member_access(p_member, p_until, p_note); $$;

revoke execute on function public.admin_set_member_access(uuid, date, text) from public, anon;
grant execute on function public.admin_set_member_access(uuid, date, text) to authenticated;

notify pgrst, 'reload schema';
