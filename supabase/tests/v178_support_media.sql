-- Scenario test for v178 (run with supabase/tests/run.sh): pictures and voice
-- in the support chat, and closing a conversation.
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

create or replace function pg_temp.dev(p_shop uuid, p_label text) returns uuid language sql security definer as
 $$ select a.id from public.device_approvals a where a.shop_id = p_shop and a.device_id = p_label $$;

insert into auth.users (id, email, email_confirmed_at) values
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c2','other@x.com', now()),
 ('00000000-0000-0000-0000-0000000000d1','boss@x.com', now());
insert into public.developers (email) values ('boss@x.com') on conflict do nothing;
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true);
set session_replication_role = origin;

select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', gen_random_uuid());
select public.support_send_media(:'shop', '', 'voice', 'AAAA', 7) ->> 'id' as voice \gset
select pg_temp.check(public.support_media(:'voice') = 'AAAA', 'owner reads the recording');
select pg_temp.check((public.support_thread(:'shop') -> 0 ->> 'media_kind') = 'voice' and (public.support_thread(:'shop') -> 0 ->> 'media_seconds') = '7', 'thread says voice, 7 s');
select pg_temp.expect_err(format('select public.support_send_media(%L, '''', ''video'', ''AAAA'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.admin_support_close(%L)', :'shop'), '42501');
select pg_temp.reset();

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_media(%L)', :'voice'), '42501');
select pg_temp.expect_err(format('select public.support_send_media(%L, '''', ''image'', ''AAAA'')', :'shop'), '42501');
select pg_temp.reset();

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', gen_random_uuid());
select public.admin_support_send_media(:'shop', '', 'image', 'BBBB') ->> 'body' as b \gset
select pg_temp.check(:'b' = 'صورة', 'developer picture');
select pg_temp.check(public.admin_support_close(:'shop') = 2, 'close removes the messages');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.support_messages) = 0 and (select count(*) from public.support_media) = 0, 'nothing left');
\echo ALL OK
