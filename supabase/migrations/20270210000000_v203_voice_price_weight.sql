-- v203: hub switches of «البيع بالصوت», «أسعار اليوم» and «البحث بالوزن».
--
-- All three are open for every shop until the developer closes them in the hub
-- («أدوات خارج الباقات»). The app treats them as open without this file too;
-- the file only lets the hub close them. Deletes nothing. Safe to run twice.
-- Not applied automatically.

insert into public.features (key, title_ar, released, always_open, full_plan, sort) values
  ('voice_sale', 'البيع بالصوت', true, true, false, 140),
  ('price_today', 'أسعار اليوم', true, true, false, 141),
  ('weight_search', 'البحث بالوزن', true, true, false, 142)
on conflict (key) do nothing;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 203 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
