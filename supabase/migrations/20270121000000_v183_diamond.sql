-- v183 «الباقة الماسية»: switches of the diamond package's own tools.
--
-- Closed for every shop until its package, or the developer, opens them from
-- the hub (not part of the older full plan). ميزان الثروة and الدرع الذهبي only
-- read what the owner already reads, so the app is what locks them. Deletes
-- nothing. Safe to run twice. Not applied automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('wealth', 'ميزان الثروة', true, false, false, 120),
  ('shield', 'الدرع الذهبي', true, false, false, 121)
on conflict (key) do nothing;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 183 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
