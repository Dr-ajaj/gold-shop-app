-- v159: the developer (only) can delete from a shop's activity log. No editing.

create or replace function private.admin_activity_delete(p_shop uuid, p_id uuid)
returns integer language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  perform private.require_developer();
  delete from public.activity_log where shop_id = p_shop and id = p_id;
  get diagnostics n = row_count;
  return n;
end $$;

-- Deletes everything written before p_before («فضّي السجل» passes "now").
create or replace function private.admin_activity_clear(p_shop uuid, p_before timestamptz)
returns integer language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  perform private.require_developer();
  if p_before is null then raise exception 'p_before is required' using errcode = '22004'; end if;
  delete from public.activity_log where shop_id = p_shop and at < p_before;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.admin_activity_delete(p_shop uuid, p_id uuid) returns integer
language sql security invoker set search_path = '' as $$ select private.admin_activity_delete(p_shop, p_id); $$;
create or replace function public.admin_activity_clear(p_shop uuid, p_before timestamptz) returns integer
language sql security invoker set search_path = '' as $$ select private.admin_activity_clear(p_shop, p_before); $$;

revoke execute on function private.admin_activity_delete(uuid, uuid), private.admin_activity_clear(uuid, timestamptz),
  public.admin_activity_delete(uuid, uuid), public.admin_activity_clear(uuid, timestamptz) from public, anon;
grant execute on function private.admin_activity_delete(uuid, uuid), private.admin_activity_clear(uuid, timestamptz),
  public.admin_activity_delete(uuid, uuid), public.admin_activity_clear(uuid, timestamptz) to authenticated;
