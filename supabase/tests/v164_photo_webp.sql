-- Scenario test for 20270102000000_v164_photo_webp.sql (run with supabase/tests/run.sh).
-- The switch reaches the app, can be closed for one shop, runs twice.
\set ON_ERROR_STOP 1
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;
create or replace function pg_temp.owner_sees() returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000a1', 'session_id', '00000000-0000-0000-0000-00000000f0a1',
    'role', 'authenticated', 'email', 'owner@x.com')::text, false);
  perform set_config('role', 'authenticated', false);
  v := public.my_features();
  perform set_config('role', 'postgres', false);
  perform set_config('request.jwt.claims', '', false);
  return v;
end $$;

insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset

\ir ../migrations/20270102000000_v164_photo_webp.sql
select pg_temp.check((select count(*) = 1 from public.features where key = 'photo_webp'), 'run twice: one row');
select pg_temp.check(pg_temp.owner_sees() -> 'known' ? 'photo_webp', 'the app knows the switch');

insert into public.shop_features (shop_id, feature, state) values (:'shop', 'photo_webp', 'on')
on conflict (shop_id, feature) do update set state = excluded.state;
select pg_temp.check(pg_temp.owner_sees() -> 'open' ? 'photo_webp', 'open for the shop');
update public.shop_features set state = 'off' where shop_id = :'shop' and feature = 'photo_webp';
select pg_temp.check(not (pg_temp.owner_sees() -> 'open' ? 'photo_webp'), 'closed from the hub');
\echo ALL OK
