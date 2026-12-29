-- Scenario test for 20270208000000_v201_support_chat_session.sql (run with supabase/tests/run.sh).
-- Owner: request → waiting → accepted → chat → ended (deleted, one line kept);
-- unanswered for 30 minutes → not available → again; cancel; staff's own
-- session; the developer opens one himself; the switch off = as before.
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

\ir ../migrations/20270208000000_v201_support_chat_session.sql
\ir ../migrations/20270208000000_v201_support_chat_session.sql
insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000d1','boss@x.com', now()),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now());
insert into public.developers (email) values ('boss@x.com') on conflict do nothing;
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;
select id as sales from public.members where shop_id = :'shop' and email = 'sales@x.com' \gset
update public.shops set support_chat_sessions = true;
\set u_owner '00000000-0000-0000-0000-0000000000a1'
\set u_sales '00000000-0000-0000-0000-0000000000c1'
\set u_dev '00000000-0000-0000-0000-0000000000d1'

-- ---------- nothing yet; no message outside a session ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'none', 'owner: nothing yet');
select pg_temp.check((public.support_chat_state(:'shop') ->> 'on')::boolean, 'sessions on');
select pg_temp.expect_err(format('select public.support_write(%L, ''مرحبا'')', :'shop'), '42501');
select pg_temp.expect_err(format('select public.support_send(%L, ''مرحبا'')', :'shop'), '42501');
select pg_temp.expect_err('select public.admin_support_chat_sessions()', '42501');

-- ---------- request → waiting ----------
select public.support_chat_request(:'shop', '  السعر ما عم يتحدث  ') ->> 'id' as s1 \gset
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'pending', 'waiting');
select pg_temp.check(public.support_chat_state(:'shop') ->> 'subject' = 'السعر ما عم يتحدث', 'subject trimmed');
select pg_temp.check(public.support_chat_request(:'shop', 'تاني') ->> 'id' = :'s1', 'asking again gives the same request');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'')', :'shop'), '42501');
select pg_temp.reset();

-- ---------- the hub sees it, accepts ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.admin_support_chat_sessions()) = 1, 'hub: one waiting');
select pg_temp.check((public.admin_support_chat_sessions() -> 0 ->> 'member_id') is null and (public.admin_support_chat_sessions() -> 0 ->> 'status') = 'pending', 'the owner''s, pending');
select pg_temp.expect_err(format('select public.admin_support_write(%L, null, ''x'')', :'shop'), '42501');
select pg_temp.check(public.admin_support_chat_accept(:'s1') ->> 'status' = 'active', 'accepted');
select pg_temp.check(public.admin_support_chat_accept(:'s1') ->> 'status' = 'active', 'accept twice is fine');
select public.admin_support_write(:'shop', null, 'أهلاً، شو المشكلة؟') ->> 'id' as d1 \gset
select pg_temp.reset();

-- ---------- they chat ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'active', 'owner: chat open');
select public.support_write(:'shop', '', 'image', 'AAAA', 0) ->> 'id' as o1 \gset
select public.support_write(:'shop', 'هي الصورة') ->> 'id' as o2 \gset
select pg_temp.check(jsonb_array_length(public.support_thread(:'shop')) = 3, 'three messages');
select pg_temp.reset();

-- ---------- end: deleted, one line stays ----------
update public.support_chat_sessions set accepted_at = now() - interval '12 minutes' where id = :'s1';
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select public.admin_support_chat_end(:'s1') as e1 \gset
select pg_temp.check((:'e1'::jsonb ->> 'status') = 'ended' and (:'e1'::jsonb ->> 'deleted')::int = 3, 'ended, 3 deleted');
select pg_temp.check((:'e1'::jsonb ->> 'seconds')::int between 715 and 730, 'about 12 minutes');
select pg_temp.expect_err(format('select public.admin_support_chat_end(%L)', :'s1'), '22023');
select pg_temp.check(public.admin_support_chat_sessions() = '[]'::jsonb, 'hub: nothing live');
select pg_temp.reset();
select pg_temp.check((select count(*) = 0 from public.support_messages where shop_id = :'shop'), 'no messages left');
select pg_temp.check((select count(*) = 0 from public.support_media), 'no pictures left');
select pg_temp.check((select subject is null and seconds > 0 and ended_at is not null from public.support_chat_sessions where id = :'s1'), 'the log line: no subject, a duration');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'ended', 'owner sees «انتهت الجلسة»');
select pg_temp.check(public.support_thread(:'shop') = '[]'::jsonb, 'owner: thread empty');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'')', :'shop'), '42501');
select pg_temp.check(public.support_chat_seen(:'shop') ->> 'status' = 'none', 'تم → first screen');

-- ---------- nobody answers for 30 minutes ----------
select public.support_chat_request(:'shop', null) ->> 'id' as s2 \gset
select pg_temp.reset();
update public.support_chat_sessions set requested_at = now() - interval '31 minutes' where id = :'s2';
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'expired', 'not available');
select pg_temp.reset();
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.expect_err(format('select public.admin_support_chat_accept(%L)', :'s2'), '22023');
select pg_temp.reset();
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select public.support_chat_request(:'shop', 'مرة تانية') ->> 'id' as s3 \gset
select pg_temp.check(:'s3' <> :'s2' and public.support_chat_state(:'shop') ->> 'status' = 'pending', 'retry = a new request');
select pg_temp.check(public.support_chat_cancel(:'shop') ->> 'status' = 'none', 'cancel while waiting');
select pg_temp.reset();

-- ---------- the developer declines a waiting one ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select public.support_chat_request(:'shop', null) ->> 'id' as s4 \gset
select pg_temp.reset();
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.admin_support_chat_end(:'s4') ->> 'status' = 'expired', 'declined = not available');
select pg_temp.reset();
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'expired', 'owner: not available');
select pg_temp.check(public.support_chat_seen(:'shop') ->> 'status' = 'none', 'seen');
select pg_temp.reset();

-- ---------- staff: their own session, apart from the owner's ----------
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select public.support_chat_request(:'shop', 'سؤال') ->> 'id' as s5 \gset
select pg_temp.reset();
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'none', 'the owner does not see staff''s');
select pg_temp.reset();
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.admin_support_chat_sessions() -> 0 ->> 'member_id' = :'sales', 'hub: the seller''s');
select public.admin_support_chat_accept(:'s5');
select pg_temp.reset();
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.check(public.support_write(:'shop', 'أول رسالة') ->> 'id' is not null, 'staff write first inside a session');
select pg_temp.reset();

-- ---------- the developer opens one himself ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.admin_support_chat_open(:'shop', null) ->> 'status' = 'active', 'opened by the developer');
select pg_temp.check(public.admin_support_chat_open(:'shop', null) ->> 'status' = 'active', 'open twice = same');
select pg_temp.check(public.admin_support_write(:'shop', null, 'مرحبا') ->> 'id' is not null, 'he writes');
select pg_temp.reset();
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'active', 'owner: chat opens by itself');
select pg_temp.expect_err(format('select public.admin_support_chat_open(%L, null)', :'shop'), '42501');
select pg_temp.reset();

-- ---------- too many requests ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.reset();
update public.support_chat_sessions set status = 'cancelled', seen = true where shop_id = :'shop' and member_id is null and status = 'active';
insert into public.support_chat_sessions (shop_id, status, seen, requested_at)
  select :'shop', 'cancelled', true, now() - interval '5 minutes' from generate_series(1, 6);
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_chat_request(%L)', :'shop'), '54000');
select pg_temp.reset();

-- ---------- switch off: the open thread as before ----------
update public.shops set support_chat_sessions = false;
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(not (public.support_chat_state(:'shop') ->> 'on')::boolean, 'off');
select pg_temp.check(public.support_write(:'shop', 'كالعادة') ->> 'id' is not null, 'writes without a session');
select pg_temp.reset();
select pg_temp.check(public.server_version() = 201, 'version');
select 'ALL OK';
