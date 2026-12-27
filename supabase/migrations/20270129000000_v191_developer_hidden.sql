-- v191 — the developer's e-mail never reaches the shop's people, also when the
-- developer account is an owner member of the shop (2026-12-27).
--
-- * chat_allowed: no staff chat with a developer account, in either direction
--   (the chat list named him by the first half of his e-mail).
-- * support_thread: the support's own lines go to the shop without the e-mail.
--
-- Deletes nothing. Safe to run twice. Not applied automatically.

create or replace function private.chat_allowed(p_a uuid, p_b uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select a.shop_id = b.shop_id and a.id <> b.id
      and not private.is_developer_email(a.email) and not private.is_developer_email(b.email)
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

create or replace function private.support_thread(p_shop uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v uuid := private.support_mine(p_shop);
begin
  update public.support_messages set read_at = now()
   where shop_id = p_shop and member_id is not distinct from v and from_developer and read_at is null;
  return coalesce((select jsonb_agg(
      to_jsonb(x) - 'user_id' - (case when x.from_developer or private.is_developer_email(x.email) then 'email' else 'user_id' end)
      order by x.created_at) from (
    select * from public.support_messages m where m.shop_id = p_shop and m.member_id is not distinct from v
    order by m.created_at desc limit 200) x), '[]'::jsonb);
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 191 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
