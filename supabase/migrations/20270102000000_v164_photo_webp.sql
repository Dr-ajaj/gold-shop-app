-- v164 «ضغط صور القطع»: the switch of the control hub for saving the photos of
-- «المعروضات» as WebP (REFERENCE rule: every new feature has a switch).
--
-- Only a switch: the bucket «pieces» takes image/webp since v160. Closed = the
-- app writes JPEG as before; photos already saved stay as they are.
-- Without this file the app compresses anyway (default-open key).
-- Safe to run twice. Not applied automatically and not meant for Dar Dahab.
insert into public.features (key, title_ar, released, full_plan, sort) values
  ('photo_webp', 'ضغط صور القطع', true, true, 97)
on conflict (key) do nothing;
