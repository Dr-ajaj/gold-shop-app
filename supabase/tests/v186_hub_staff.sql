-- Scenario test for v186 (run with supabase/tests/run.sh): the hub's staff act only with a signed ticket and only what its buttons say.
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

-- A plain Postgres has no Vault: its stand-in, and the migration again on top of it.
select to_regclass('vault.decrypted_secrets') is null as novault \gset
select set_config('t.plain', :'novault', false);
\if :novault
  \ir stub_extensions.sql
  \ir ../migrations/20270124000000_v186_hub_staff.sql
\endif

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

\set u_dev '00000000-0000-0000-0000-0000000000d1'
insert into auth.users (id, email, email_confirmed_at) values (:'u_dev', 'boss@x.com', now());
insert into public.developers (email) values ('boss@x.com') on conflict do nothing;
insert into public.shop_features (shop_id, feature, state) values (:'shop', 'staff_chat', 'on') on conflict do nothing;
set session_replication_role = replica;
update public.shops set license_type = 'until', license_until = current_date + 10, license_active = true, license_paused = false, support_numbers_visible = false where id = :'shop';
set session_replication_role = origin;

-- The developer's hub sets the secret; nobody else can.
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err(format('select public.admin_staff_key(%L)', repeat('k', 64)), '42501');
select pg_temp.expect_err('select public.admin_auth_events()', '42501');
select pg_temp.expect_err('select private.staff_call(null, null, ''admin_shops'', ''{}'')', '42501');
select pg_temp.reset();
-- not linked yet
create or replace function pg_temp.call(p_keys text[], p_do text, p_args jsonb default '{}', p_ro boolean default false, p_exp int default 600, p_key text default repeat('k', 64))
returns jsonb language plpgsql as $$
declare t text := json_build_object('v', 1, 'email', 'help@hub.com', 'name', 'موظف', 'keys', p_keys, 'ro', p_ro, 'exp', extract(epoch from now())::bigint + p_exp)::text;
  s text := encode(extensions.hmac(t, p_key, 'sha256'), 'hex'); r jsonb; old text := current_setting('role');
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', false);
  perform set_config('role', 'anon', false);
  r := public.staff_call(t, s, p_do, p_args);
  perform set_config('role', old, false);
  return r;
end $$;
create or replace function pg_temp.refused(p_keys text[], p_do text, p_args jsonb default '{}', p_ro boolean default false, p_exp int default 600, p_key text default repeat('k', 64))
returns boolean language plpgsql as $$
begin perform pg_temp.call(p_keys, p_do, p_args, p_ro, p_exp, p_key); return false;
exception when insufficient_privilege then return true; end $$;
select pg_temp.check(pg_temp.refused('{shop.status}', 'admin_shops'), 'no secret: no way in');
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select public.admin_staff_key(repeat('k', 64));
select pg_temp.reset();

-- Tickets.
select pg_temp.check(pg_temp.call('{shop.status}', 'admin_shops') -> 0 ->> 'shop_id' = :'shop', 'a good ticket works');
select pg_temp.check(pg_temp.refused('{shop.status}', 'admin_shops', '{}', false, 600, repeat('x', 64)), 'another secret');
select pg_temp.check(pg_temp.refused('{shop.status}', 'admin_shops', '{}', false, -5), 'an old ticket');
select pg_temp.check(pg_temp.refused('{}', 'admin_shops'), 'no buttons at all');
do $$ declare t text := '{"keys":["chat.read"],"exp":99999999999,"ro":false,"email":"h@x"}'; begin
  perform public.staff_call(replace(t, 'chat.read', 'members.block'), encode(extensions.hmac(t, repeat('k', 64), 'sha256'), 'hex'), 'admin_shops', '{}');
  raise exception 'CHECK FAILED: a changed ticket';
exception when insufficient_privilege then null; end $$;

-- Every act needs its button; everything that is not on the list is refused whatever the buttons.
do $$
declare a record; k text; every text[] := array['chat.read','chat.reply','chat.staff','chat.close','shop.status','shop.notes','shop.info','shop.message','shop.theme',
    'members.requests','members.edit','members.block','devices.decide','devices.rules','tools.switches','tools.package','tools.news','license.extend',
    'money.view','money.pay','money.edit','care.crashes','care.servers','care.backup','care.push','office.leads','office.templates'];
begin
  for a in select * from private.staff_acts loop
    if a.keys <> '{*}' then
      if not a.keys <@ every then raise exception 'CHECK FAILED: unknown button on %', a.fn; end if;
      if not pg_temp.refused(array(select unnest(every) except select unnest(a.keys)), a.fn) then raise exception 'CHECK FAILED: % without its button', a.fn; end if;
      foreach k in array a.keys loop -- the button lets it through to the act itself
        begin perform pg_temp.call(array[k], a.fn);
        exception when others then if sqlerrm in ('not allowed', 'bad ticket', 'read only') then raise exception 'CHECK FAILED: % with %', a.fn, k; end if;
        end;
      end loop;
    end if;
    if a.writes and not pg_temp.refused(every, a.fn, '{}', true) then raise exception 'CHECK FAILED: % in read-only mode', a.fn; end if;
    -- The plain runner skips the migrations that need http.
    if current_setting('t.plain') <> 't' and a.fn <> 'server_version' and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = a.fn) then raise exception 'CHECK FAILED: % does not exist', a.fn; end if;
  end loop;
  for a in select proname as fn from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and not exists (select 1 from private.staff_acts x where x.fn = proname) loop
    if not pg_temp.refused(every, a.fn) then raise exception 'CHECK FAILED: % is reachable', a.fn; end if;
  end loop;
end $$;
select pg_temp.check((select count(*) = 0 from private.staff_acts where fn in ('admin_set_password','admin_set_pause','shop_export','storage_clean','storage_reset',
  'admin_activity_delete','admin_activity_clear','admin_set_min_build','admin_set_web_skip','admin_set_feature_released','admin_set_shop_name','admin_staff_key','admin_connect_hub_push')), 'his alone');

-- Really done, under the employee's name.
select pg_temp.check(pg_temp.call('{shop.message}', 'admin_set_owner_message', jsonb_build_object('p_shop', :'shop', 'p_message', 'أهلاً')) ->> 'owner_message' = 'أهلاً', 'message to the owner');
select pg_temp.check(pg_temp.call('{chat.reply}', 'admin_support_write', jsonb_build_object('p_shop', :'shop', 'p_member', null, 'p_body', 'مرحبا')) ->> 'email' = 'help@hub.com', 'an answer carries the employee''s email');
select pg_temp.check(pg_temp.refused('{chat.reply}', 'admin_support_write', jsonb_build_object('p_shop', :'shop', 'p_member', :'sales', 'p_body', 'x')), 'a member''s chat needs its own button');
select pg_temp.call('{chat.staff}', 'admin_support_write', jsonb_build_object('p_shop', :'shop', 'p_member', :'sales', 'p_body', 'للموظف')) is not null as x \gset
select pg_temp.check(jsonb_array_length(pg_temp.call('{chat.read}', 'admin_support_all')) = 1, 'without it the member''s chat is not seen');
select pg_temp.check(jsonb_array_length(pg_temp.call('{chat.read,chat.staff}', 'admin_support_all')) = 2, 'with it, it is');
select pg_temp.check(pg_temp.refused('{chat.close}', 'admin_support_close_one', jsonb_build_object('p_shop', :'shop', 'p_member', :'sales')), 'nor closed');

-- Members: never an owner.
select pg_temp.check(pg_temp.refused('{members.edit}', 'admin_save_member', jsonb_build_object('p_shop', :'shop', 'p_member', null, 'p_email', 'n@x.com', 'p_role', 'owner')), 'no new owner');
select pg_temp.check(pg_temp.refused('{members.edit}', 'admin_save_member', jsonb_build_object('p_shop', :'shop', 'p_member', :'owner', 'p_email', 'z@x.com', 'p_role', 'sales')), 'the owner is not changed');
select pg_temp.check(pg_temp.refused('{members.block}', 'admin_set_block', jsonb_build_object('p_member', :'owner', 'p_blocked', true)), 'nor blocked');
select pg_temp.check(pg_temp.refused('{members.block}', 'admin_remove_member', jsonb_build_object('p_member', :'owner')), 'nor removed');
select pg_temp.check(pg_temp.refused('{members.requests}', 'admin_approve_user', jsonb_build_object('p_user', :'u_other', 'p_shop', :'shop', 'p_role', 'owner')), 'nor approved as one');
select pg_temp.check(pg_temp.call('{members.edit}', 'admin_save_member', jsonb_build_object('p_shop', :'shop', 'p_member', null, 'p_email', 'n@x.com', 'p_role', 'sales')) ->> 'role' = 'sales', 'a seller is');
select pg_temp.call('{members.block}', 'admin_remove_member', jsonb_build_object('p_member', :'viewer')) is null as x \gset
select pg_temp.check(not exists (select 1 from public.members where id = :'viewer'), 'a void act runs');

-- Licence: only longer, by a year at most.
set session_replication_role = replica; update public.shops set license_note = 'سرّي' where id = :'shop';  set session_replication_role = origin;
select pg_temp.check(pg_temp.call('{license.extend}', 'admin_set_license', jsonb_build_object('p_shop', :'shop', 'p_type', 'until', 'p_until', current_date + 370, 'p_active', true)) ->> 'until' = (current_date + 370)::text, 'a year more');
select pg_temp.check((select license_note = 'سرّي' from public.shops where id = :'shop'), 'the admin''s note stays');
select pg_temp.check(not (pg_temp.call('{license.extend}', 'admin_shops') -> 0) ? 'note' and not pg_temp.call('{shop.message}', 'admin_set_owner_message', jsonb_build_object('p_shop', :'shop', 'p_message', 'x')) ? 'note', 'and is never shown');
select pg_temp.check(pg_temp.refused('{license.extend}', 'admin_set_license', jsonb_build_object('p_shop', :'shop', 'p_type', 'permanent', 'p_until', null, 'p_active', true)), 'never permanent');
select pg_temp.check(pg_temp.refused('{license.extend}', 'admin_set_license', jsonb_build_object('p_shop', :'shop', 'p_type', 'until', 'p_until', current_date + 371, 'p_active', false)), 'never cancelled');
select pg_temp.check(pg_temp.refused('{license.extend}', 'admin_set_license', jsonb_build_object('p_shop', :'shop', 'p_type', 'until', 'p_until', current_date + 5, 'p_active', true)), 'never shorter');
select pg_temp.check(pg_temp.refused('{license.extend}', 'admin_set_license', jsonb_build_object('p_shop', :'shop', 'p_type', 'until', 'p_until', current_date + 900, 'p_active', true)), 'never far away');

-- The shop's numbers stay with its owner.
insert into public.activity_log (shop_id, email, action, entity, details) values (:'shop', 'sales@x.com', 'add', 'sales', '{"new":{"total":999}}');
select pg_temp.check((select bool_and(not x ? 'details') from jsonb_array_elements(pg_temp.call('{shop.status}', 'admin_activity', jsonb_build_object('p_shop', :'shop'))) x), 'log without numbers');
set session_replication_role = replica; update public.shops set support_numbers_visible = true where id = :'shop'; set session_replication_role = origin;
select pg_temp.check((select bool_and(not x ? 'details') from jsonb_array_elements(pg_temp.call('{shop.status}', 'admin_activity', jsonb_build_object('p_shop', :'shop'))) x), 'nor when support itself sees the numbers');
select pg_temp.check(not (pg_temp.call('{chat.read}', 'admin_shops') -> 0 ? 'until'), 'a chat ticket sees only the shop''s name');

-- The mark ends with the act, and a made-up one is worth nothing.
do $$ begin
  perform pg_temp.call('{shop.status}', 'admin_shops');
  if private.is_developer() then raise exception 'CHECK FAILED: the mark stayed'; end if;
  perform set_config('gold.staff_mark', 'x', true);
  if private.is_developer() then raise exception 'CHECK FAILED: a made-up mark'; end if;
  perform set_config('gold.staff_mark', '', true);
end $$;
select pg_temp.as_user(:'u_dev', gen_random_uuid());
select pg_temp.check(jsonb_array_length(public.admin_shops()) > 0, 'the developer still works');
select pg_temp.as_user(:'u_owner', gen_random_uuid());
select pg_temp.expect_err('select public.admin_shops()', '42501');
select pg_temp.reset();
select pg_temp.check(public.server_version() = 186, 'version');
select 'ALL OK v186';
