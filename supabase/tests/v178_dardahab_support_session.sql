-- Scenario test for 20270117000000_dardahab_support_session.sql (run with supabase/tests/run.sh).
-- The functions app 1.3.30 and older hubs call stay as they were; the new
-- app: request → waiting → accepted → text / picture / voice / reply → ended;
-- unanswered, cancelled, opened by the developer; nobody else gets in; the
-- shop's own records are not touched.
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
\set u_owner '00000000-0000-0000-0000-0000000000a1'
\set u_sales '00000000-0000-0000-0000-0000000000c1'
\set u_dev '00000000-0000-0000-0000-0000000000d1'

-- What must not change: every row outside the support tables, the version.
create or replace function pg_temp.others() returns text language plpgsql as $$
declare t text; k bigint; r text := '';
begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename not like 'support_%' order by 1 loop
    execute format('select count(*) from public.%I', t) into k; r := r || t || k || ' ';
  end loop;
  return r;
end $$;
select pg_temp.others() as others, public.server_version() as version \gset

-- ---------- a message of app 1.3.30 is there; the file again keeps it ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select public.support_send(:'shop', 'من التطبيق القديم') ->> 'id' as old \gset
select pg_temp.reset();
\ir ../migrations/20270117000000_dardahab_support_session.sql
\ir ../migrations/20270117000000_dardahab_support_session.sql
select pg_temp.check((select count(*) from public.support_messages where id = :'old') = 1, 'the old message is kept');
select pg_temp.check(public.server_version() = :version, 'server_version() is not touched');

-- ---------- app 1.3.30: writes and reads with no session, the hub answers ----------
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_send(:'shop', ' رسالة ثانية ') ->> 'body' = 'رسالة ثانية', 'old app sends');
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.admin_support_inbox()) = 2, 'old hub lists');
select pg_temp.check(jsonb_array_length(public.admin_support_all()) = 2, 'hub lists');
select pg_temp.check((public.admin_support_all() -> 0) ?& array['id','shop_id','shop_name','body','from_developer','created_at','read_at','media_kind','media_seconds','media_wave','reply_to'], 'hub: every field');
select pg_temp.check(public.admin_support_reply(:'shop', 'رد قديم') ->> 'from_developer' = 'true', 'old hub answers');
select pg_temp.expect_err(format('select public.admin_support_write(p_shop => %L, p_member => null, p_body => ''x'')', :'shop'), '42501');
select pg_temp.check(public.admin_support_chat_open(p_shop => :'shop', p_member => null) ->> 'status' = 'active', 'hub opens a chat with the old app');
select pg_temp.check(public.admin_support_write(p_shop => :'shop', p_member => null, p_body => 'أهلين', p_wave => '', p_reply => :'old') ->> 'reply_to' = :'old', 'hub answers the old app');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.support_thread(:'shop')) = 4, 'old app reads all');
select pg_temp.check(public.support_send(:'shop', 'شكراً') is not null, 'old app sends inside a session');
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.admin_support_close(p_shop => :'shop') = 5, 'close deletes the conversation');
select pg_temp.check((public.admin_support_chat_end(p_id => (public.admin_support_chat_sessions() -> 0 ->> 'id')::uuid) ->> 'deleted')::int = 0, 'end after close');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_thread(:'shop') = '[]', 'old app: empty, no error');
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'ended', 'ended until seen');
select pg_temp.check(public.support_chat_seen(:'shop') ->> 'status' = 'none', 'seen');

-- ---------- request → waiting ----------
select pg_temp.check(public.support_chat_state(:'shop') @> '{"on":true,"status":"none"}', 'nothing yet');
select pg_temp.expect_err(format('select public.support_write(%L, ''مرحبا'')', :'shop'), '42501');
select public.support_chat_request(p_shop => :'shop', p_subject => '  السعر ما عم يتحدث  ') ->> 'id' as s1 \gset
select pg_temp.check(public.support_chat_state(:'shop') @> '{"status":"pending","subject":"السعر ما عم يتحدث","wait_minutes":30}', 'waiting');
select pg_temp.check(public.support_chat_request(:'shop', 'مرة ثانية') ->> 'id' = :'s1', 'the same request again');
select pg_temp.expect_err(format('select public.support_write(%L, ''مرحبا'')', :'shop'), '42501');

-- ---------- who may not ----------
select pg_temp.expect_err('select public.admin_support_chat_sessions()', '42501');
select pg_temp.expect_err(format('select public.admin_support_chat_accept(%L)', :'s1'), '42501');
select pg_temp.expect_err('select public.admin_support_people()', '42501');
select pg_temp.expect_err('select public.admin_support_all()', '42501');
select pg_temp.expect_err(format('select public.admin_support_close(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select private.support_put(%L, ''x'', null, null, 0, null, null, true)', :'shop'), '42501');
select pg_temp.expect_err('select * from public.support_chat_sessions', '42501');
select pg_temp.expect_err('select * from public.support_media', '42501');
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_chat_state(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.support_chat_request(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'')', :'shop'), '42501');
select pg_temp.reset();
select pg_temp.check(not has_function_privilege('anon', p.oid, 'execute'), 'anon: no ' || p.proname)
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private') and p.proname ~ '^(admin_)?support_' order by p.proname;

-- ---------- accept → chat, as the hub calls it ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check((public.admin_support_people() -> 0) @> jsonb_build_object('shop_id', :'shop', 'member_id', null, 'role', 'owner'), 'hub: people');
select pg_temp.check((public.admin_support_chat_sessions() -> 0) @> jsonb_build_object('id', :'s1', 'shop_id', :'shop', 'status', 'pending', 'member_id', null)
  and (public.admin_support_chat_sessions() -> 0) ?& array['shop_name','subject','requested_at','accepted_at','member_role'], 'hub: the request');
select pg_temp.check(public.admin_support_chat_accept(p_id => :'s1') ->> 'status' = 'active', 'accepted');
select pg_temp.check(public.admin_support_chat_accept(:'s1') ->> 'status' = 'active', 'accepted twice is fine');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'active', 'open by itself');
select public.support_write(p_shop => :'shop', p_body => 'مرحبا', p_reply => null) ->> 'id' as m1 \gset
select public.support_write(p_shop => :'shop', p_body => '', p_kind => 'image', p_data => 'aW1n', p_seconds => 0, p_wave => '', p_reply => :'m1') ->> 'id' as m2 \gset
select public.support_write(p_shop => :'shop', p_body => '', p_kind => 'voice', p_data => 'dm9p', p_seconds => 7, p_wave => '05af', p_reply => null) ->> 'id' as m3 \gset
select pg_temp.expect_err(format('select public.support_write(%L, ''  '')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'', ''video'', ''aa'')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'', p_reply => gen_random_uuid())', :'shop'), '22023');
select pg_temp.check(public.support_media(:'m2') = 'aW1n', 'own picture');
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_media(%L)', :'m2'), '42501');
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.support_media(p_id => :'m3') = 'dm9p', 'hub hears the recording');
select public.admin_support_read(p_shop => :'shop', p_member => null);
select pg_temp.check(not exists (select 1 from jsonb_array_elements(public.admin_support_all()) x where x ->> 'read_at' is null), 'read');
select pg_temp.check(public.admin_support_write(p_shop => :'shop', p_member => null, p_body => '', p_kind => 'voice', p_data => 'dm9p', p_seconds => 3, p_wave => 'ff', p_reply => :'m1') @> '{"media_kind":"voice","media_seconds":3,"media_wave":"ff","from_developer":true}', 'hub sends a recording');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check((select array_agg(x ->> 'media_kind') from jsonb_array_elements(public.support_thread(:'shop')) x) = array[null, 'image', 'voice', 'voice'], 'the whole chat, oldest first');

-- ---------- end: the conversation goes, one line stays ----------
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.admin_support_chat_end(p_id => :'s1') @> '{"status":"ended","deleted":4}', 'ended');
select pg_temp.expect_err(format('select public.admin_support_chat_end(%L)', :'s1'), '22023');
select pg_temp.expect_err(format('select public.admin_support_chat_accept(%L)', :'s1'), '22023');
select pg_temp.reset();
select pg_temp.check((select count(*) from public.support_messages) + (select count(*) from public.support_media) = 0, 'messages and files deleted');
select pg_temp.check((select status = 'ended' and subject is null and seconds >= 0 from public.support_chat_sessions where id = :'s1'), 'one line stays');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'ended', 'the owner sees the end');
select pg_temp.check(public.support_chat_seen(:'shop') ->> 'status' = 'none', 'done');

-- ---------- cancel, nobody answers, the developer opens it himself ----------
select public.support_chat_request(:'shop', null);
select pg_temp.check(public.support_chat_cancel(:'shop') ->> 'status' = 'none', 'cancelled');
select public.support_chat_request(:'shop', '') ->> 'id' as s2 \gset
select pg_temp.reset();
update public.support_chat_sessions set requested_at = now() - interval '31 minutes' where id = :'s2';
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'status' = 'expired', 'not available now');
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.admin_support_chat_sessions() = '[]', 'nothing waits');
select pg_temp.expect_err(format('select public.admin_support_chat_accept(%L)', :'s2'), '22023');
select public.admin_support_chat_open(p_shop => :'shop', p_member => null) ->> 'id' as s3 \gset
select pg_temp.check(public.admin_support_chat_open(:'shop') ->> 'id' = :'s3', 'one live session');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(public.support_chat_state(:'shop') ->> 'id' = :'s3', 'it opens on the shop''s side');
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select public.admin_support_chat_end(:'s3');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
do $$ begin for i in 1..3 loop
  perform public.support_chat_request((select id from public.shops order by customer_no limit 1));
  perform public.support_chat_cancel((select id from public.shops order by customer_no limit 1));
end loop; end $$;
select pg_temp.expect_err(format('select public.support_chat_request(%L)', :'shop'), '54000');

select pg_temp.reset();
select pg_temp.check(pg_temp.others() = :'others', 'no other table lost or gained a row');
select 'ALL OK';
