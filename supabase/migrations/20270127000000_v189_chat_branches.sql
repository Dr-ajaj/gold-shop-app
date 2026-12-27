-- v189 «المراسلة» follows the branches (REFERENCE §65): a manager writes with the
-- staff of his own branch. The owner writes with everyone, and a manager of
-- every branch with all the staff. A shop without branches changes nothing.
-- Deletes nothing. Safe to run twice. Not applied automatically.

create or replace function private.chat_allowed(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select a.shop_id = b.shop_id and a.id <> b.id
      and b.active and b.user_id is not null and not b.blocked_by_developer and not b.locked_by_owner
      and private.member_in_date(b.access_until)
      and case when a.role = 'owner' or b.role = 'owner' then a.role <> b.role
               else (a.role = 'manager') <> (b.role = 'manager')
                 and (not private.feature_open(a.shop_id, 'branches')
                   -- no row = the main branch; a row without a branch = every one
                   or exists (select 1 from public.branch_staff s where s.id in (a.id, b.id) and s.branch_id is null)
                   or coalesce((select s.branch_id from public.branch_staff s where s.id = a.id), m.id)
                      is not distinct from coalesce((select s.branch_id from public.branch_staff s where s.id = b.id), m.id)) end
    from public.members a cross join public.members b
      left join public.branches m on m.shop_id = b.shop_id and m.main
    where a.id = p_a and b.id = p_b), false);
$$;
revoke all on function private.chat_allowed(uuid, uuid) from public, anon, authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 189 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
