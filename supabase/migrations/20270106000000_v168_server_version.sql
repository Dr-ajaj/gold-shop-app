-- v168: this server says which SQL version it is on (the hub shows it per
-- shop). EVERY later migration replaces server_version() with its own number;
-- test/data/server_version_test.dart fails when one forgets.
create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 168 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
