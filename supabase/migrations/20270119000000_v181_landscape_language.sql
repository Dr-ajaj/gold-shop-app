-- v181: switches of the sideways phone layout and of the app's language.
--
-- Both are in no package: open for every shop until the developer closes them
-- in the hub («أدوات خارج الباقات»). Only the Saudi app has them; another shop's
-- app ignores the rows. Deletes nothing. Safe to run twice. Not applied
-- automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('phone_landscape', 'واجهة الجوال بالعرض', true, true, false, 111),
  ('app_language', 'لغة التطبيق', true, true, false, 112)
on conflict (key) do nothing;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 181 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
