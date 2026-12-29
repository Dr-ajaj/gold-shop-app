-- Scenario test for 20270206000000_v199_support_entry.sql (run with supabase/tests/run.sh).
-- The developer gets the shop only after its yes: request → blocked → yes → in,
-- the shop paused → sign-out → the shop goes on; a no; an unanswered request;
-- a closed app; idle; the switch off.
\set ON_ERROR_STOP 1
create or replace function pg_temp.as_user(p_sub uuid, p_sess uuid) returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', false);
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub, 'session_id', p_sess, 'role','authenticated',
    'email', (select email from auth.users where id = p_sub))::text, false);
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

\ir ../migrations/20270206000000_v199_support_entry.sql
\ir ../migrations/20270206000000_v199_support_entry.sql
insert into public.developers (email) values ('dev@example.com') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','dev@example.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000b1','manager@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
update public.members set email = 'owner@x.com', user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@dardahab.local';
select id as shop from public.shops \gset
set session_replication_role = replica;
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'manager@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  -- the developer has a member row of his own too: it must not let him in
  (:'shop', 'dev@example.com', 'owner', '00000000-0000-0000-0000-0000000000d1', true);
insert into public.customers (shop_id, name) values (:'shop', 'زبون');
set session_replication_role = origin;
begin;
insert into public.shops (name_ar, customer_no) values ('محل جديد', 99) returning support_consent as new_shop_on \gset
rollback;
select pg_temp.check(:'new_shop_on'::boolean, 'on by default for a new shop');
-- (run.sh switched it off for the older scenarios)
update public.shops set support_consent = true;

create or replace function pg_temp.owner() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', '10000000-0000-0000-0000-0000000000a1') $$;
create or replace function pg_temp.dev() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', '10000000-0000-0000-0000-0000000000d1') $$;
create or replace function pg_temp.manager() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', '10000000-0000-0000-0000-0000000000b1') $$;
create or replace function pg_temp.seller() returns void language sql as $$
  select pg_temp.reset(); select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', '10000000-0000-0000-0000-0000000000c1') $$;
create or replace function pg_temp.last_id() returns uuid language plpgsql as $$
declare r text := current_setting('role'); v uuid;
begin
  perform set_config('role', 'postgres', false);
  select id into v from public.support_sessions order by requested_at desc, ctid desc limit 1;
  perform set_config('role', r, false);
  return v;
end $$;

-- ---------- before any request: nothing of the shop ----------
select pg_temp.dev();
select pg_temp.check(public.support_state() ->> 'status' = 'none' and (public.support_state() ->> 'on')::boolean, 'no request yet');
select pg_temp.check(not private.is_developer(), 'no developer rights');
select pg_temp.check(not private.is_member(:'shop'), 'his member row does not let him in');
select pg_temp.check(not private.has_role(:'shop', array['owner']), 'no owner role either');
select pg_temp.check((select count(*) = 0 from public.customers), 'no customers to read');
select pg_temp.check((public.access_status() ->> 'developer')::boolean, 'access_status still says developer');
select pg_temp.check((public.access_status() ->> 'support_waiting')::boolean, '… and that he waits');
select pg_temp.check(not private.is_developer(), 'the probe ends with access_status');
select pg_temp.expect_err(format('insert into public.customers (shop_id, name) values (%L, %L)', :'shop', 'x'), '42501');

-- ---------- request → yes → in, the shop paused ----------
select pg_temp.check(public.support_request() ->> 'status' = 'pending', 'request waits');
select pg_temp.check(public.support_request() ->> 'status' = 'pending', 'a second request is the same one');
select pg_temp.reset();
select pg_temp.check((select count(*) = 1 from public.support_sessions), 'one row');
select pg_temp.dev();
select pg_temp.check(not private.is_developer(), 'still nothing while it waits');
select pg_temp.expect_err(format('select public.support_answer(%L, true)', pg_temp.last_id()), '42501');
select pg_temp.seller();
select pg_temp.check(public.support_state() -> 'ask' = 'null'::jsonb, 'sales are not asked');
select pg_temp.expect_err(format('select public.support_answer(%L, true)', pg_temp.last_id()), '42501');
select pg_temp.owner();
select pg_temp.check(public.support_state() -> 'ask' ->> 'id' = pg_temp.last_id()::text, 'the owner is asked');
select pg_temp.check(not (public.support_state() ->> 'paused')::boolean, 'not paused yet');
select pg_temp.manager();
select pg_temp.check(public.support_state() -> 'ask' ->> 'id' = pg_temp.last_id()::text, 'the manager is asked too');
select pg_temp.owner();
select pg_temp.check(public.support_answer(pg_temp.last_id(), true) ->> 'paused' = 'true', 'yes → the owner''s app pauses');
select pg_temp.seller();
select pg_temp.check((public.support_state() ->> 'paused')::boolean, 'the staff pause too');
select pg_temp.manager();
select pg_temp.expect_err(format('select public.support_answer(%L, false)', pg_temp.last_id()), 'GS409');
select pg_temp.dev();
select pg_temp.check(public.support_state() ->> 'status' = 'approved', 'developer: approved');
select pg_temp.check(private.is_developer() and private.is_member(:'shop'), 'developer rights now');
select pg_temp.check((select count(*) = 1 from public.customers), 'he reads the shop');
select pg_temp.check(public.support_beat(true) ->> 'status' = 'approved', 'heartbeat');

-- ---------- sign-out → the shop goes on ----------
select pg_temp.check(public.support_end() ->> 'status' = 'ended', 'signed out');
select pg_temp.check(not private.is_developer() and (select count(*) = 0 from public.customers), 'locked again');
select pg_temp.owner();
select pg_temp.check(not (public.support_state() ->> 'paused')::boolean, 'the owner''s app goes on');
select pg_temp.seller();
select pg_temp.check(public.support_end() is null, 'support_end does nothing for others');

-- ---------- no ----------
select pg_temp.dev();
select public.support_request();
select pg_temp.manager();
select pg_temp.check(public.support_answer(pg_temp.last_id(), false) -> 'ask' = 'null'::jsonb, 'the manager says no');
select pg_temp.dev();
select pg_temp.check(public.support_state() ->> 'status' = 'rejected', 'developer: rejected');
select pg_temp.check(not private.is_developer() and (select count(*) = 0 from public.customers), 'stays out');
select pg_temp.owner();
select pg_temp.check(not (public.support_state() ->> 'paused')::boolean, 'no pause after a no');

-- ---------- nobody answers for 15 minutes ----------
select pg_temp.dev();
select public.support_request();
select pg_temp.reset();
-- (the earlier rows go further back, so this one stays the newest)
update public.support_sessions set requested_at = requested_at - interval '1 hour' where id <> pg_temp.last_id();
update public.support_sessions set requested_at = now() - interval '16 minutes' where id = pg_temp.last_id();
select pg_temp.dev();
select pg_temp.check(public.support_state() ->> 'status' = 'expired', 'unanswered → expired');
select pg_temp.owner();
select pg_temp.check(public.support_state() -> 'ask' = 'null'::jsonb, 'the owner is no longer asked');
select pg_temp.expect_err(format('select public.support_answer(%L, true)', pg_temp.last_id()), 'GS409');

-- ---------- the app closed (no heartbeat 5 min) / idle 60 min ----------
select pg_temp.dev();
select public.support_request();
select pg_temp.owner();
select public.support_answer(pg_temp.last_id(), true);
select pg_temp.reset();
update public.support_sessions set last_seen_at = now() - interval '6 minutes' where id = pg_temp.last_id();
select pg_temp.dev();
select pg_temp.check(not private.is_developer(), 'a closed app has no rights at once');
select pg_temp.check(public.support_state() ->> 'end_reason' = 'closed', 'closed → ended');
select public.support_request();
select pg_temp.owner();
select public.support_answer(pg_temp.last_id(), true);
select pg_temp.reset();
update public.support_sessions set last_active_at = now() - interval '61 minutes' where id = pg_temp.last_id();
select pg_temp.dev();
select pg_temp.check(public.support_beat(false) ->> 'end_reason' = 'idle', 'idle → ended');
select pg_temp.owner();
select pg_temp.check(not (public.support_state() ->> 'paused')::boolean, 'the shop goes on');

-- ---------- the activity log, without the developer's e-mail ----------
select pg_temp.check((select count(*) >= 12 from public.activity_log where entity = 'support_access'), 'every step is logged');
select pg_temp.check((select count(*) = 0 from public.activity_log where entity = 'support_access' and email = 'dev@example.com'), 'no developer e-mail');
select pg_temp.check((select string_agg(distinct details ->> 'step', ',' order by details ->> 'step') from public.activity_log
  where entity = 'support_access') = 'approved,ended_closed,ended_idle,ended_signed_out,expired,rejected,requested', 'the steps');
select pg_temp.check((select count(*) >= 3 from public.activity_log where entity = 'support_access'
  and details ->> 'step' = 'approved' and email in ('owner@x.com')), 'the owner''s yes carries the owner');

-- ---------- switched off: as before v199 ----------
select pg_temp.reset();
update public.shops set support_consent = false;
select pg_temp.dev();
select pg_temp.check(private.is_developer() and private.is_member(:'shop'), 'off → developer as before');
select pg_temp.check(not (public.support_state() ->> 'on')::boolean, 'off says so');
select pg_temp.check(public.support_request() ->> 'status' <> 'pending', 'off → no request');
select pg_temp.reset();
select pg_temp.check(public.server_version() = 199, 'version');
select 'ALL OK';
