-- v167: the cash close knows what went out (security review, 2026-12-25).
--
-- 1. purchases, scrap_purchases and expenses say which drawer they were paid
--    from. Empty = cash, as before. The USD amounts are not touched.
-- 2. One cash close per day: a new close of the same day replaces the one
--    before it, which stays in its table and in the activity log.
--
-- Needs v166. Safe to run twice. Not applied automatically.
do $$
declare t text;
begin
  foreach t in array array['purchases','scrap_purchases','expenses'] loop
    continue when to_regclass('public.' || t) is null;
    execute format('alter table public.%I
      add column if not exists pay_method text check (pay_method in (''cash'',''shamcash'',''card'',''mada'',''visa'',''mastercard'',''amex'',''tamara'',''tabby'')),
      add column if not exists pay_currency text check (pay_currency in (''USD'',''SYP'',''SAR'',''EUR'')),
      add column if not exists pay_rate numeric check (pay_rate > 0)', t);
  end loop;
end $$;

create or replace function private.one_close_per_day() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended('cash_close:' || new.shop_id::text || new.date::text, 0));
  if new.deleted_at is null then
    update public.cash_closes set deleted_at = now()
     where shop_id = new.shop_id and date = new.date and id <> new.id and deleted_at is null;
  end if;
  return null;
end $$;
revoke execute on function private.one_close_per_day() from public, anon, authenticated;
drop trigger if exists cash_closes_one_per_day on public.cash_closes;
create trigger cash_closes_one_per_day after insert on public.cash_closes
  for each row execute function private.one_close_per_day();
