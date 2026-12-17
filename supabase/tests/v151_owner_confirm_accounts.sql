-- Scenario test for 20261220000000_v151_owner_confirm_accounts.sql (run with supabase/tests/run.sh).
-- The owner sees unconfirmed sign-ups (never the developer, another shop's
-- people, owner rows or rejected ones), confirms one with a staff role, a row
-- he added by e-mail gets linked + the chosen role; the owner role is refused
-- by the server; staff can't call it; the switch closes it; the staff limit
-- still applies and rolls the confirmation back.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid, p_sess uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'session_id', p_sess, 'role','authenticated')::text, false);
  perform set_config('role', 'authenticated', false);
end $$;
create or replace function pg_temp.reset() returns void language plpgsql as $$
begin perform set_config('role', 'postgres', false); perform set_config('request.jwt.claims', '', false); end $$;
create or replace function pg_temp.expect_err(p_sql text, p_state text) returns text language plpgsql as $$
begin
  execute p_sql;
  raise exception 'EXPECTED ERROR % but succeeded: %', p_state, p_sql;
exception when others then
  if sqlstate <> p_state then raise exception 'EXPECTED % got % (%) for %', p_state, sqlstate, sqlerrm, p_sql; end if;
  return 'ok ' || p_state || ' ' || sqlerrm;
end $$;
create or replace function pg_temp.check(p_ok boolean, p_what text) returns text language plpgsql as $$
begin
  if p_ok is distinct from true then raise exception 'CHECK FAILED: %', p_what; end if;
  return 'ok CHECK ' || p_what;
end $$;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000a2','owner2@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
-- unconfirmed sign-ups
insert into auth.users (id, email, created_at) values
 ('00000000-0000-0000-0000-0000000000e1','added@x.com', now() - interval '2 hour'),
 ('00000000-0000-0000-0000-0000000000e2','walkin@x.com', now() - interval '1 hour'),
 ('00000000-0000-0000-0000-0000000000e3','other@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e4','dr.mohammedajaj@gmail.com', now()),
 ('00000000-0000-0000-0000-0000000000e5','rejected@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e6','newowner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000e7','third@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
insert into public.shops (name_ar, customer_no) values ('محل تاني', 2) returning id as shop2 \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop2', 'owner2@x.com', 'owner', '00000000-0000-0000-0000-0000000000a2', true),
  (:'shop2', 'other@x.com', 'sales', null, true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'added@x.com', 'viewer', null, true),
  (:'shop', 'newowner@x.com', 'owner', null, true);
insert into public.signup_rejections (user_id, email) values ('00000000-0000-0000-0000-0000000000e5', 'rejected@x.com');
set session_replication_role = origin;

select pg_temp.check(private.feature_open(:'shop', 'staff_confirm'), 'existing shop: switch on');
select pg_temp.check((select released and full_plan from public.features where key = 'staff_confirm'), 'released, full plan');

-- ---------- owner's list ----------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.owner_unconfirmed_accounts(:'shop') as list \gset
select pg_temp.check(jsonb_array_length(:'list'::jsonb) = 3, 'three accounts: walkin, third, added');
select pg_temp.check((:'list'::jsonb)->0->>'email' = 'third@x.com', 'newest first');
select pg_temp.check(not (:'list'::jsonb)::text like '%dr.mohammedajaj%', 'developer never listed');
select pg_temp.check(not (:'list'::jsonb)::text like '%other@x.com%', 'other shop''s member not listed');
select pg_temp.check(not (:'list'::jsonb)::text like '%rejected@x.com%', 'developer-rejected not listed');
select pg_temp.check(not (:'list'::jsonb)::text like '%newowner@x.com%', 'owner row not listed');
select pg_temp.check((select x->>'member_role' = 'viewer' and x->>'member_id' is not null
  from jsonb_array_elements(:'list'::jsonb) x where x->>'email' = 'added@x.com'), 'added row carries its role');
select pg_temp.check((select x->>'member_role' is null
  from jsonb_array_elements(:'list'::jsonb) x where x->>'email' = 'walkin@x.com'), 'walk-in has no row');

-- owner role refused by the server, whatever the app sends
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e2', 'owner')$$, '42501');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e2', 'boss')$$, '42501');
-- not a candidate: developer / other shop / owner row / already confirmed
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e4', 'sales')$$, 'P0002');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e3', 'sales')$$, 'P0002');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e6', 'sales')$$, 'P0002');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000c1', 'sales')$$, 'P0002');
-- another shop's id: not his shop
select pg_temp.expect_err($$select public.owner_unconfirmed_accounts('$$ || :'shop2' || $$')$$, '42501');

-- confirm the row he added (viewer → manager, with a date)
select public.owner_confirm_account(:'shop', '00000000-0000-0000-0000-0000000000e1', 'manager', '2027-01-31') as m1 \gset
select pg_temp.reset();
select pg_temp.check((select email_confirmed_at is not null from auth.users where id = '00000000-0000-0000-0000-0000000000e1'), 'added: e-mail confirmed');
select pg_temp.check((select count(*) = 1 from public.members where shop_id = :'shop' and email = 'added@x.com'), 'added: no duplicate row');
select pg_temp.check((select user_id = '00000000-0000-0000-0000-0000000000e1' and role = 'manager' and access_until = '2027-01-31' and active
  from public.members where shop_id = :'shop' and email = 'added@x.com'), 'added: linked, manager, date');

-- confirm a walk-in (new row, sales)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select public.owner_confirm_account(:'shop', '00000000-0000-0000-0000-0000000000e2', 'sales') as m2 \gset
select pg_temp.reset();
select pg_temp.check((select user_id = '00000000-0000-0000-0000-0000000000e2' and role = 'sales' and active and added_by = '00000000-0000-0000-0000-0000000000a1'
  from public.members where shop_id = :'shop' and email = 'walkin@x.com'), 'walk-in: member, sales, added by owner');
select pg_temp.check((select email_confirmed_at is not null from auth.users where id = '00000000-0000-0000-0000-0000000000e2'), 'walk-in: confirmed');

-- staff (not owner) can't list or confirm
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1','10000000-0000-0000-0000-0000000000c1');
select pg_temp.expect_err($$select public.owner_unconfirmed_accounts('$$ || :'shop' || $$')$$, '42501');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e7', 'sales')$$, '42501');
select pg_temp.reset();

-- staff limit: over the limit → refused and the e-mail stays unconfirmed
set session_replication_role = replica; update public.shops set staff_limit = 1, staff_limit_set = true where id = :'shop'; set session_replication_role = origin;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e7', 'sales')$$, 'P0001');
select pg_temp.reset();
select pg_temp.check((select email_confirmed_at is null from auth.users where id = '00000000-0000-0000-0000-0000000000e7'), 'limit: nothing confirmed');
set session_replication_role = replica; update public.shops set staff_limit = null, staff_limit_set = true where id = :'shop'; set session_replication_role = origin;

-- switch closed from the hub → refused
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'staff_confirm', 'off')
  on conflict (shop_id, feature) do update set state = 'off';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($$select public.owner_unconfirmed_accounts('$$ || :'shop' || $$')$$, '42501');
select pg_temp.expect_err($$select public.owner_confirm_account('$$ || :'shop' || $$', '00000000-0000-0000-0000-0000000000e7', 'sales')$$, '42501');
select pg_temp.check(not ((public.my_features())->'open' ? 'staff_confirm') and ((public.my_features())->'known' ? 'staff_confirm'), 'app sees it closed');
select pg_temp.reset();

-- run twice: the hub's 'off' stays
\ir ../migrations/20261220000000_v151_owner_confirm_accounts.sql
select pg_temp.check(not private.feature_open(:'shop', 'staff_confirm'), 'run twice keeps the hub''s off');

-- a new shop on basic: closed; on full: open
insert into public.shops (name_ar, customer_no, plan, license_type, license_active) values ('جديد', 9, 'full', 'permanent', true) returning id as shop9 \gset
select pg_temp.check(private.feature_open(:'shop9', 'staff_confirm'), 'new full shop: open');
set session_replication_role = replica; update public.shops set plan = 'basic' where id = :'shop9'; set session_replication_role = origin;
select pg_temp.check(not private.feature_open(:'shop9', 'staff_confirm'), 'new basic shop: closed');

select 'ALL OK';
