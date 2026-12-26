-- v175: one harmless call the developer hub makes every hour, so a free
-- Supabase project is not paused for inactivity. It reads nothing.

create or replace function public.keep_alive() returns timestamptz
language sql stable set search_path = '' as $$ select now() $$;
revoke all on function public.keep_alive() from public;
grant execute on function public.keep_alive() to anon, authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 175 $$;
