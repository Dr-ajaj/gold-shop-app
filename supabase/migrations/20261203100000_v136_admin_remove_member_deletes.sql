-- «إزالة» in the developer panel really removes the member (it used to only
-- deactivate it). The account itself stays; the developer's own row can't be removed.
create or replace function private.admin_remove_member(p_member uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.members;
begin
  perform private.require_developer();
  select * into m from public.members where id = p_member;
  if m.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  if private.is_developer_email(m.email) then raise exception 'not allowed' using errcode = '42501'; end if;
  delete from public.join_requests where user_id = m.user_id and shop_id = m.shop_id;
  delete from public.members where id = p_member;
end $$;
