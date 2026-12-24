-- v162 «باركود القطعة»: the code on a piece's own tag (the supplier's or the
-- shop's), so reading it finds the piece in «المعروضات». Needs v160.
--
-- 1. display_pieces.barcode: text as read, null = none. NOT unique: a
--    supplier may print one model code on several pieces; the app then asks.
-- 2. Switch 'piece_barcode' in the control hub.
--
-- Access rules, the calculation and every other column stay as they are.
-- Safe to run twice. Not applied automatically and not meant for Dar Dahab.
-- An app with this column refuses to save pieces on a server without it
-- (PGRST204), so apply v160 and v162 together.
alter table public.display_pieces add column if not exists barcode text;
alter table public.display_pieces drop constraint if exists display_pieces_barcode_check;
alter table public.display_pieces add constraint display_pieces_barcode_check
  check (barcode is null or (barcode = btrim(barcode) and length(barcode) between 1 and 512));

insert into public.features (key, title_ar, released, full_plan, sort) values
  ('piece_barcode', 'قراءة باركود القطعة', true, true, 95)
on conflict (key) do nothing;
