-- Scenario test for 20261202700000_v133_admin_set_password.sql (run with supabase/tests/run.sh).
-- Developer-only: sets a new bcrypt password (sign-in works with it, the old one
-- stops working), revokes sessions, optionally confirms the e-mail; owners and
-- anon are refused; short / missing passwords and unknown accounts fail.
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

insert into auth.users (id, email, email_confirmed_at, encrypted_password) values
 ('00000000-0000-0000-0000-0000000000d1','dr.mohammedajaj@gmail.com', now(), extensions.crypt('devpass', extensions.gen_salt('bf'))),
 ('00000000-0000-0000-0000-0000000000a1','owner@x.com', now(), extensions.crypt('oldpass1', extensions.gen_salt('bf')));
insert into auth.users (id, email, encrypted_password) values
 ('00000000-0000-0000-0000-0000000000e1','Unconfirmed@x.com', extensions.crypt('oldpass2', extensions.gen_salt('bf')));
update public.members set email = 'owner@x.com' where email = 'owner@dardahab.local';
insert into auth.sessions (id, user_id) values ('20000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a1');
insert into auth.refresh_tokens (token, user_id, session_id) values ('tok', '00000000-0000-0000-0000-0000000000a1', '20000000-0000-0000-0000-0000000000a1');

-- owners / staff can't call either RPC; the private ones are not reachable directly by anon
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1','10000000-0000-0000-0000-0000000000a1');
select pg_temp.expect_err($q$select public.admin_set_password('00000000-0000-0000-0000-0000000000e1', 'hacked1')$q$, '42501');
select pg_temp.reset();
set role anon;
select pg_temp.expect_err($q$select public.admin_set_password('00000000-0000-0000-0000-0000000000e1', 'hacked1')$q$, '42501');
select pg_temp.reset();
select pg_temp.check((select encrypted_password = extensions.crypt('oldpass2', encrypted_password) from auth.users where id = '00000000-0000-0000-0000-0000000000e1'), 'refused calls changed nothing');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
-- validation
select pg_temp.expect_err($q$select public.admin_set_password('00000000-0000-0000-0000-0000000000a1', '12345')$q$, '22023');
select pg_temp.expect_err($q$select public.admin_set_password('00000000-0000-0000-0000-0000000000a1', null)$q$, '22023');
select pg_temp.expect_err($q$select public.admin_set_password('00000000-0000-0000-0000-0000000000f9', 'newpass1')$q$, 'P0002');
-- owner: new password, sessions revoked, password never in the result
select public.admin_set_password('00000000-0000-0000-0000-0000000000a1', 'newpass1') as r1 \gset
select pg_temp.check(:'r1'::jsonb = jsonb_build_object('user_id','00000000-0000-0000-0000-0000000000a1','email','owner@x.com','confirmed',true), 'result is {user_id,email,confirmed}');
select pg_temp.check(position('newpass1' in :'r1') = 0, 'password not returned');
select pg_temp.reset();
select pg_temp.check((select encrypted_password = extensions.crypt('newpass1', encrypted_password) and encrypted_password like '$2%' from auth.users where id = '00000000-0000-0000-0000-0000000000a1'), 'new bcrypt password works');
select pg_temp.check((select encrypted_password <> extensions.crypt('oldpass1', encrypted_password) from auth.users where id = '00000000-0000-0000-0000-0000000000a1'), 'old password no longer works');
select pg_temp.check(not exists (select 1 from auth.sessions where user_id = '00000000-0000-0000-0000-0000000000a1')
  and not exists (select 1 from auth.refresh_tokens where user_id = '00000000-0000-0000-0000-0000000000a1'), 'sessions revoked');
-- unconfirmed: without p_confirm stays unconfirmed, with it gets confirmed
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1','10000000-0000-0000-0000-0000000000d1');
select pg_temp.check((public.admin_set_password('00000000-0000-0000-0000-0000000000e1', 'pass123') ->> 'confirmed')::boolean = false, 'still unconfirmed');
select pg_temp.check(public.admin_set_password('00000000-0000-0000-0000-0000000000e1', 'pass456', true) = jsonb_build_object('user_id','00000000-0000-0000-0000-0000000000e1','email','unconfirmed@x.com','confirmed',true), 'confirmed with p_confirm');
-- the developer may change his own
select pg_temp.check(public.admin_set_password('00000000-0000-0000-0000-0000000000d1', 'devpass2') ->> 'email' = 'dr.mohammedajaj@gmail.com', 'developer own password');
select pg_temp.reset();
select pg_temp.check((select encrypted_password = extensions.crypt('pass456', encrypted_password) and email_confirmed_at is not null from auth.users where id = '00000000-0000-0000-0000-0000000000e1'), 'unconfirmed account now confirmed with new password');

select 'ALL OK';
