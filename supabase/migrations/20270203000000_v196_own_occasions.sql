-- v196 — «مناسباتك»: occasions of the shop's own, and the new tool names (2026-12-28).
--
-- 1. public.customer_occasions also keeps an occasion that is not a
--    customer's («مناسبة أخرى»): customer_id empty and a free name
--    (1–60 letters). A customer's occasion is as before (no name). The
--    owner-only policy of v187 (`vip` switch) covers both, nothing else
--    changes: the row stays the shop's (shop_id), is stamped and synced as
--    before, and a deleted customer still takes their occasions with them.
-- 2. The names the owner sees (public.features.title_ar), as the app now
--    writes them: «قيمة ذهبك الآن», «ذهب التعويض», «مناسباتك»,
--    «مبيعات المواسم», «ملخص اليوم». The keys stay the same.
-- 3. server_version() = 196.
--
-- Not applied by Claude. Paste in the SQL Editor of the server the Saudi base
-- shops use (gold-saudi), after v195.

-- ================================================================ 1. own occasions
alter table public.customer_occasions alter column customer_id drop not null;
alter table public.customer_occasions add column if not exists name text;

alter table public.customer_occasions drop constraint if exists customer_occasions_whose;
alter table public.customer_occasions add constraint customer_occasions_whose check (
  (customer_id is not null and name is null)
  or (customer_id is null and name is not null and length(btrim(name)) between 1 and 60)
);

-- ================================================================ 2. names
update public.features set title_ar = 'قيمة ذهبك الآن'  where key = 'wealth';
update public.features set title_ar = 'ذهب التعويض'     where key = 'shield';
update public.features set title_ar = 'مناسباتك'        where key = 'vip';
update public.features set title_ar = 'مبيعات المواسم'  where key = 'seasons';
update public.features set title_ar = 'ملخص اليوم'      where key = 'day_summary';

-- ================================================================ 3. version
create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 196 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
