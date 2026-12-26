-- Scenario test for v182 (run with supabase/tests/run.sh): replies, waves and the developer with any member.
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
 ('00000000-0000-0000-0000-0000000000b1','mgr@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c1','sales@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c2','viewer@x.com', now()),
 ('00000000-0000-0000-0000-0000000000c3','stranger@x.com', now());
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
select id as shop from public.shops order by customer_no limit 1 \gset
set session_replication_role = replica;
update public.members set user_id = '00000000-0000-0000-0000-0000000000a1' where email = 'owner@x.com';
insert into public.members (shop_id, email, role, user_id, active) values
  (:'shop', 'mgr@x.com', 'manager', '00000000-0000-0000-0000-0000000000b1', true),
  (:'shop', 'sales@x.com', 'sales', '00000000-0000-0000-0000-0000000000c1', true),
  (:'shop', 'viewer@x.com', 'viewer', '00000000-0000-0000-0000-0000000000c2', true);
set session_replication_role = origin;
select id as owner from public.members where shop_id = :'shop' and email = 'owner@x.com' \gset
select id as mgr from public.members where shop_id = :'shop' and email = 'mgr@x.com' \gset
select id as sales from public.members where shop_id = :'shop' and email = 'sales@x.com' \gset
select id as viewer from public.members where shop_id = :'shop' and email = 'viewer@x.com' \gset
\set u_owner '00000000-0000-0000-0000-0000000000a1'
\set u_mgr '00000000-0000-0000-0000-0000000000b1'
\set u_sales '00000000-0000-0000-0000-0000000000c1'
\set u_viewer '00000000-0000-0000-0000-0000000000c2'
\set u_other '00000000-0000-0000-0000-0000000000c3'

\ir ../migrations/20270120000000_v182_chats.sql
\ir ../migrations/20270120000000_v182_chats.sql
\set u_dev '00000000-0000-0000-0000-0000000000d1'
insert into auth.users (id, email, email_confirmed_at) values (:'u_dev', 'boss@x.com', now());
insert into public.developers (email) values ('boss@x.com') on conflict do nothing;
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'staff_chat', 'on');

-- the owner, through the old call and the new one
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select public.support_send(:'shop', 'سؤال') ->> 'id' as o1 \gset
select public.support_write(:'shop', '', 'voice', 'AAAA', 7, '0f3a', :'o1') ->> 'id' as o2 \gset
select pg_temp.check((select x ->> 'media_wave' = '0f3a' and x ->> 'reply_to' = :'o1' from jsonb_array_elements(public.support_thread(:'shop')) x where x ->> 'id' = :'o2'), 'the wave and the reply come back');
select pg_temp.expect_err(format('select public.support_write(%L, ''  '')', :'shop'), '22023');
select pg_temp.expect_err(format('select public.support_write(%L, '''', ''voice'', ''AAAA'', 1, ''XY'')', :'shop'), '23514');
select pg_temp.expect_err('select public.admin_support_all()', '42501');
select pg_temp.expect_err('select public.admin_support_people()', '42501');
select pg_temp.reset();

-- staff cannot start, and see nothing of the owner's
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.check(public.support_peek(:'shop') is null, 'staff: nothing open');
select pg_temp.check(public.support_thread(:'shop') = '[]'::jsonb, 'staff do not see the owner''s conversation');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'')', :'shop'), '42501');
select pg_temp.expect_err(format('select public.support_send(%L, ''x'')', :'shop'), '42501');
select pg_temp.expect_err(format('select public.support_media(%L)', :'o2'), '42501');
select pg_temp.expect_err(format('select public.admin_support_write(%L, %L, ''x'')', :'shop', :'sales'), '42501');
select pg_temp.reset();

-- the developer writes to a salesperson
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check((select count(*) from jsonb_array_elements(public.admin_support_people()) p where p ->> 'shop_id' = :'shop') = 4, 'owner + three staff');
select public.admin_support_write(:'shop', :'sales', 'مرحبا') ->> 'id' as d1 \gset
select pg_temp.expect_err(format('select public.admin_support_write(%L, %L, ''x'')', :'shop', :'owner'), '42501');
select pg_temp.expect_err(format('select public.admin_support_write(%L, %L, ''x'', null, null, 0, null, %L)', :'shop', :'sales', :'o1'), '22023');
select pg_temp.check((select (m ->> 'read_at') is null from jsonb_array_elements(public.admin_support_all()) m where m ->> 'id' = :'o1'), 'the owner''s message stays unread');
select pg_temp.reset();

select pg_temp.as_user(:'u_viewer', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_media(%L)', :'d1'), '42501');
select pg_temp.check(public.support_peek(:'shop') is null, 'another employee sees nothing');
select pg_temp.reset();
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(not (public.support_thread(:'shop')::text like '%مرحبا%'), 'nor does the owner');
select pg_temp.reset();

-- the salesperson reads and answers
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.check((public.support_peek(:'shop') ->> 'unread') = '1', 'one unread');
select pg_temp.check(jsonb_array_length(public.support_thread(:'shop')) = 1, 'opens it');
select pg_temp.check((public.support_peek(:'shop') ->> 'unread') = '0', 'read');
select public.support_write(:'shop', '', 'image', 'CCCC', 0, null, :'d1') ->> 'id' as s1 \gset
select pg_temp.check(public.support_media(:'s1') = 'CCCC', 'own picture');
select pg_temp.expect_err(format('select public.support_write(%L, ''x'', null, null, 0, null, %L)', :'shop', :'o1'), '22023');
select pg_temp.reset();

-- old hub calls keep to the owner's conversation
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(public.support_media(:'s1') = 'CCCC', 'the developer opens the picture');
select pg_temp.check(not exists (select 1 from jsonb_array_elements(public.admin_support_inbox()) m where m ->> 'id' = :'s1'), 'an older hub does not mix them');
select pg_temp.check((select m ->> 'member_name' = 'sales' and m ->> 'read_at' is null from jsonb_array_elements(public.admin_support_all()) m where m ->> 'id' = :'s1'), 'who wrote, unread');
select public.admin_support_read(:'shop', :'sales');
select pg_temp.check((select m ->> 'read_at' is not null from jsonb_array_elements(public.admin_support_all()) m where m ->> 'id' = :'s1'), 'read now');
select pg_temp.check((public.admin_support_reply(:'shop', 'رد') ->> 'member_id') is null, 'the old reply goes to the owner');
select pg_temp.check((public.admin_support_send_media(:'shop', '', 'image', 'DDDD') ->> 'body') = 'صورة', 'the old picture call');
select pg_temp.check(public.admin_support_close(:'shop') = 4, 'the old close leaves the staff');
select pg_temp.check(public.admin_support_close_one(:'shop', :'sales') = 2, 'closing the salesperson''s');
select public.admin_support_write(:'shop', :'sales', 'ثانية') ->> 'id' as d2 \gset
select pg_temp.check(public.admin_set_feature(:'shop', 'support_staff', 'off') is not null, 'the hub closes the switch');
select pg_temp.check((select count(*) from jsonb_array_elements(public.admin_support_people()) p where p ->> 'shop_id' = :'shop') = 1, 'only the owner is left');
select pg_temp.expect_err(format('select public.admin_support_write(%L, %L, ''x'')', :'shop', :'sales'), '42501');
select pg_temp.check(not public.translate_open(:'shop'), 'translation is closed');
select pg_temp.check(public.admin_set_feature(:'shop', 'chat_translate', 'on') is not null, 'and opens from the hub');
select pg_temp.reset();
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_thread(%L)', :'shop'), '42501');
select pg_temp.check(public.translate_open(:'shop'), 'a member may translate');

-- «المراسلة»
select public.chat_send(:'shop', :'owner', 'قديم') as c1 \gset
select public.chat_write(:'shop', :'owner', '', 'voice', 'BBBB', 3, '12ab', :'c1') as c2 \gset
select pg_temp.check((select m ->> 'reply' = :'c1' and m ->> 'wave' = '12ab' from jsonb_array_elements(public.chat_state(:'shop') -> 'people') p, jsonb_array_elements(p -> 'messages') m where m ->> 'id' = :'c2'), 'reply and wave in the staff chat');
select pg_temp.expect_err(format('select public.chat_write(%L, %L, ''x'', null, null, 0, null, %L)', :'shop', :'mgr', :'c1'), '22023');
select pg_temp.reset();
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.expect_err(format('select public.chat_state(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.chat_media(%L)', :'c2'), '42501');
select pg_temp.reset();
select pg_temp.as_user(:'u_other', gen_random_uuid());
select pg_temp.expect_err(format('select public.support_thread(%L)', :'shop'), '42501');
select pg_temp.check(not coalesce(public.translate_open(:'shop'), false), 'a stranger may not translate');
select pg_temp.reset();
select pg_temp.check(public.server_version() = 182, 'version');
select 'ALL OK';
