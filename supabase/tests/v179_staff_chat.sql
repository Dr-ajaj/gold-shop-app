-- Scenario test for v179 (run with supabase/tests/run.sh): «المراسلة».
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
\set u_other '00000000-0000-0000-0000-0000000000c3'

-- closed until the hub opens it
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err(format('select public.chat_state(%L)', :'shop'), '42501');
select pg_temp.reset();
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'staff_chat', 'on');

-- who sees whom
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.chat_state(:'shop') -> 'people') = 3, 'owner sees everyone');
select public.chat_send(:'shop', :'sales', 'مرحبا') as m1 \gset
select pg_temp.reset();
select pg_temp.as_user(:'u_mgr', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.chat_state(:'shop') -> 'people') = 3, 'manager sees owner and staff');
select pg_temp.check(not (public.chat_state(:'shop')::text like '%مرحبا%'), 'manager does not see the owner''s words to staff');
select pg_temp.reset();
select pg_temp.as_user(:'u_sales', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.chat_state(:'shop') -> 'people') = 2, 'staff see owner and manager only');
select pg_temp.expect_err(format('select public.chat_send(%L, %L, ''x'')', :'shop', :'viewer'), '42501');
select pg_temp.expect_err(format('select public.chat_send(%L, %L, ''  '')', :'shop', :'owner'), '22023');
select pg_temp.expect_err(format('select public.chat_send(%L, %L, '''', ''video'', ''AAAA'')', :'shop', :'owner'), '22023');
select pg_temp.expect_err('select * from public.chat_messages', '42501');
select pg_temp.expect_err('select private.chat_purge()', '42501');
select public.chat_read(:'shop', :'owner');
select public.chat_typing(:'shop', :'owner');
select public.chat_send(:'shop', :'mgr', '', 'voice', 'BBBB', 7) as voice \gset
select pg_temp.check(public.chat_media(:'voice') = 'BBBB', 'sender reads the recording');
select pg_temp.reset();
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err(format('select public.chat_media(%L)', :'voice'), '42501');
select pg_temp.check((select bool_or((p ->> 'typing')::boolean) from jsonb_array_elements(public.chat_state(:'shop') -> 'people') p), 'typing shows');
select pg_temp.check((select (p -> 'messages' -> 0 ->> 'read')::boolean from jsonb_array_elements(public.chat_state(:'shop') -> 'people') p where p ->> 'id' = :'sales'), 'read mark');
select pg_temp.reset();
select pg_temp.as_user(:'u_other', gen_random_uuid());
select pg_temp.expect_err(format('select public.chat_state(%L)', :'shop'), '42501');
select pg_temp.expect_err(format('select public.chat_media(%L)', :'voice'), '42501');
select pg_temp.reset();

-- 24 hours after the LAST message everything goes, files too
update public.chat_messages set created_at = now() - interval '30 hours' where id = :'m1';
insert into public.chat_messages (shop_id, from_member, to_member, body, created_at) values (:'shop', :'sales', :'owner', 'late', now() - interval '23 hours');
update public.chat_messages set created_at = now() - interval '25 hours' where id = :'voice';
select private.chat_purge();
select pg_temp.check((select count(*) from public.chat_messages) = 2, 'a newer message keeps the older one');
select pg_temp.check((select count(*) from public.chat_media) = 0, 'the recording went with its conversation');
update public.chat_messages set created_at = created_at - interval '2 hours';
select private.chat_purge();
select pg_temp.check((select count(*) from public.chat_messages) = 0, 'all gone');
select 'ALL OK';
