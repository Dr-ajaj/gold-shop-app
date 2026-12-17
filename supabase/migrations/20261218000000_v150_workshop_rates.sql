-- v150 «نسبة الهالك والأجور لكل ورشة» (REFERENCE §32, decision 2026-12-17). Needs v147.
-- (v149 is the prices screen; it is not needed here.)
--
-- Each workshop keeps its own calculation settings, editable on any move:
--   loss_rate       الهالك per gram received (0.085 → 10 g gives 0.85 g, 10.85 g owed)
--   wage_rate       the workshop's wage per gram
--   wage_unit       'usd' or 'gold' (wages owed in dollars or in gold grams)
--   wage_basis      wage counted on the received weight or on the weight with loss
--   paid_at_pickup  wages are paid in full when the work is collected
-- Each move keeps the values it was entered with (wage_unit, loss_rate,
-- wage_rate, wage_basis), so old moves keep their meaning.
-- Old rows: no loss rate, wages in dollars, nothing else changes.
-- Sales, purchases and the calculation are not touched. Safe to run twice.

alter table public.workshops add column if not exists loss_rate numeric not null default 0;
alter table public.workshops add column if not exists wage_rate numeric not null default 0;
alter table public.workshops add column if not exists wage_unit text not null default 'usd';
alter table public.workshops add column if not exists wage_basis text not null default 'received';
alter table public.workshops add column if not exists paid_at_pickup boolean not null default false;

alter table public.workshop_moves add column if not exists wage_unit text not null default 'usd';
alter table public.workshop_moves add column if not exists loss_rate numeric;
alter table public.workshop_moves add column if not exists wage_rate numeric;
alter table public.workshop_moves add column if not exists wage_basis text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'workshops_wage_unit_check') then
    alter table public.workshops add constraint workshops_wage_unit_check check (wage_unit in ('usd','gold'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'workshops_wage_basis_check') then
    alter table public.workshops add constraint workshops_wage_basis_check check (wage_basis in ('received','with_loss'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'workshops_rates_check') then
    alter table public.workshops add constraint workshops_rates_check check (loss_rate >= 0 and wage_rate >= 0);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'workshop_moves_wage_unit_check') then
    alter table public.workshop_moves add constraint workshop_moves_wage_unit_check check (wage_unit in ('usd','gold'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'workshop_moves_wage_basis_check') then
    alter table public.workshop_moves add constraint workshop_moves_wage_basis_check check (wage_basis is null or wage_basis in ('received','with_loss'));
  end if;
end $$;

notify pgrst, 'reload schema';
