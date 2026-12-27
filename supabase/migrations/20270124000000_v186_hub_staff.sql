-- v186: people who work in the hub. They get no account on this server. The
-- hub signs a ticket (who, which buttons, ten minutes) with a secret only it
-- and this server know; public.staff_call checks it and runs one act from the
-- list below, if the ticket has its button. What is not on the list has no way
-- in: passwords, a new owner, pausing or cancelling a shop, a permanent
-- licence, taking all the data out, restoring, clearing. Needs v182 and v184.
-- Safe to run twice. Not applied automatically.

create table if not exists private.staff_acts (
  fn text primary key,          -- the public function the act runs
  keys text[] not null,         -- any of these buttons
  writes boolean not null
);
revoke all on private.staff_acts from public, anon, authenticated;
insert into private.staff_acts (fn, keys, writes) values
  ('admin_shops',              '{*}', false),
  ('server_version',           '{*}', false),
  ('admin_support_all',        '{chat.read}', false),
  ('admin_support_inbox',      '{chat.read}', false),
  ('admin_support_people',     '{chat.read}', false),
  ('support_media',            '{chat.read}', false),
  ('translate_open',           '{chat.read}', false),
  ('admin_support_read',       '{chat.read}', false),
  ('admin_support_write',      '{chat.reply,chat.staff}', true),
  ('admin_support_close_one',  '{chat.close}', true),
  ('admin_support_close',      '{chat.close}', true),
  ('admin_presence',           '{shop.status,devices.decide}', false),
  ('admin_devices',            '{shop.status,devices.decide}', false),
  ('admin_activity',           '{shop.status}', false),
  ('admin_auth_events',        '{shop.status}', false),
  ('admin_price_health',       '{shop.status,care.servers}', false),
  ('storage_status',           '{shop.status,care.servers}', false),
  ('admin_app_config',         '{shop.status,care.servers,care.backup,tools.switches}', false),
  ('admin_set_owner_message',  '{shop.message}', true),
  ('admin_set_theme',          '{shop.theme}', true),
  ('screen_prices',            '{shop.theme}', false),
  ('admin_screen_theme',       '{shop.theme}', true),
  ('admin_members',            '{members.requests,members.edit,members.block,care.backup}', false),
  ('admin_pending_users',      '{members.requests}', false),
  ('admin_unconfirmed_users',  '{members.requests}', false),
  ('admin_approve_user',       '{members.requests}', true),
  ('admin_reject_user',        '{members.requests}', true),
  ('admin_confirm_email',      '{members.requests}', true),
  ('admin_save_member',        '{members.edit}', true),
  ('admin_set_block',          '{members.block}', true),
  ('admin_remove_member',      '{members.block}', true),
  ('admin_shop_devices',       '{devices.decide,devices.rules}', false),
  ('admin_decide_device',      '{devices.decide}', true),
  ('admin_set_device_block',   '{devices.decide}', true),
  ('admin_set_device_rules',   '{devices.rules}', true),
  ('admin_features',           '{tools.switches,tools.package,care.backup}', false),
  ('admin_staff_limit',        '{tools.switches,tools.package,care.backup}', false),
  ('admin_set_feature',        '{tools.switches,tools.package}', true),
  ('admin_set_feature_limits', '{tools.switches,tools.package}', true),
  ('admin_set_staff_limit',    '{tools.switches,tools.package}', true),
  ('admin_set_plan',           '{tools.package}', true),
  ('admin_whats_new',          '{tools.news}', false),
  ('admin_upsert_whats_new',   '{tools.news}', true),
  ('admin_set_whats_new_show', '{tools.news}', true),
  ('admin_set_shop_whats_new', '{tools.news}', true),
  ('admin_set_license',        '{license.extend}', true),
  ('admin_set_lock_grace',     '{license.extend}', true),
  ('admin_push_tokens',        '{care.push}', false)
on conflict (fn) do update set keys = excluded.keys, writes = excluded.writes;

-- ---------------------------------------------------------------- the act in progress

-- Marks this transaction as an act of the hub's staff. The mark is a signature
-- of the transaction itself, so a setting written by anything else is worth
-- nothing, and it ends with the transaction.
create or replace function private.staff_mark() returns text
language plpgsql volatile security definer set search_path = '' as $$
begin
  return encode(extensions.hmac('act:' || pg_current_xact_id()::text || ':' || pg_backend_pid()::text,
    (select decrypted_secret from vault.decrypted_secrets where name = 'hub_staff_secret'), 'sha256'), 'hex');
end $$;
create or replace function private.staff_acting() returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare v text := current_setting('gold.staff_mark', true);
begin
  if coalesce(v, '') = '' then return false; end if;
  return v is not distinct from private.staff_mark();
end $$;

-- As in v161, or an act that staff_call has already checked.
create or replace function private.is_developer()
returns boolean language sql stable security definer set search_path = '' as $$
  select (exists (
    select 1 from auth.users u join public.developers d on d.email = lower(u.email)
    where u.id = (select auth.uid()) and u.email_confirmed_at is not null)
    and private.second_code_ok())
    or private.staff_acting();
$$;

-- What a button alone does not say: who the act is done to, and how far.
create or replace function private.staff_check(p_do text, a jsonb, p_keys text[]) returns void
language plpgsql stable security definer set search_path = '' as $$
declare s public.shops; m uuid;
begin
  if p_do in ('admin_save_member', 'admin_approve_user') and coalesce(a ->> 'p_role', '') not in ('manager', 'sales', 'viewer') then
    raise exception 'not allowed: owner' using errcode = '42501';
  end if;
  if p_do in ('admin_save_member', 'admin_set_block', 'admin_remove_member') and exists (
      select 1 from public.members x where x.role = 'owner'
        and (x.id = (a ->> 'p_member')::uuid or x.email = lower(trim(a ->> 'p_email')))) then
    raise exception 'not allowed: owner' using errcode = '42501';
  end if;
  if p_do = 'admin_set_license' then
    select * into s from public.shops where id = (a ->> 'p_shop')::uuid;
    if a ->> 'p_type' is distinct from 'until' or (a ->> 'p_active')::boolean is not true
       or s.license_type <> 'until' or not s.license_active or s.license_paused
       or (a ->> 'p_until')::date is null
       or (a ->> 'p_until')::date < coalesce(s.license_until, current_date)
       or (a ->> 'p_until')::date > greatest(coalesce(s.license_until, current_date), current_date) + 367 then
      raise exception 'not allowed: licence' using errcode = '42501';
    end if;
  end if;
  if p_do = 'admin_set_lock_grace' and (a ->> 'p_until')::timestamptz > now() + interval '31 days' then
    raise exception 'not allowed: licence' using errcode = '42501';
  end if;
  -- Chats: the owner's needs chat.reply, a member's chat.staff.
  if p_do = 'admin_support_write' and not (case when a ->> 'p_member' is null then 'chat.reply' else 'chat.staff' end = any (p_keys)) then
    raise exception 'not allowed: chat' using errcode = '42501';
  end if;
  if p_do = 'support_media' then
    select member_id into m from public.support_messages where id = (a ->> 'p_id')::uuid;
  elsif p_do in ('admin_support_read', 'admin_support_close_one') then
    m := (a ->> 'p_member')::uuid;
  end if;
  if m is not null and not 'chat.staff' = any (p_keys) then raise exception 'not allowed: chat' using errcode = '42501'; end if;
end $$;

-- What an answer may show.
create or replace function private.staff_trim(p_do text, a jsonb, p_keys text[], r jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_do = 'admin_shops' then
    if not p_keys && array['shop.status', 'license.extend', 'shop.message', 'shop.theme', 'care.backup'] then
      return (select coalesce(jsonb_agg(jsonb_build_object('shop_id', x -> 'shop_id', 'name_ar', x -> 'name_ar', 'customer_no', x -> 'customer_no')), '[]') from jsonb_array_elements(r) x);
    end if;
    return (select coalesce(jsonb_agg(x - 'note'), '[]') from jsonb_array_elements(r) x); -- the note is the admin's alone
  elsif p_do in ('admin_support_all', 'admin_support_people') and not 'chat.staff' = any (p_keys) then
    return (select coalesce(jsonb_agg(x), '[]') from jsonb_array_elements(r) x where x ->> 'member_id' is null);
  elsif p_do = 'admin_activity' and not coalesce((select s.support_numbers_visible from public.shops s where s.id = (a ->> 'p_shop')::uuid), false) then
    -- Who did what and when. The shop's numbers and customers only if its owner opened them.
    return (select coalesce(jsonb_agg(x - 'details'), '[]') from jsonb_array_elements(r) x);
  end if;
  -- Changes of the licence answer with the shop's row: without that note too.
  if jsonb_typeof(r) = 'object' then return r - 'note'; end if;
  return r;
end $$;

create or replace function private.staff_call(p_ticket text, p_sig text, p_do text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_secret text; t jsonb; v_keys text[]; act private.staff_acts; f record; a jsonb := coalesce(p_args, '{}');
  v_list text := ''; v_claims text := coalesce(current_setting('request.jwt.claims', true), ''); r jsonb; i int; n text;
begin
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'hub_staff_secret';
  if v_secret is null or p_ticket is null or length(p_ticket) > 4000
     or p_sig is distinct from encode(extensions.hmac(p_ticket, v_secret, 'sha256'), 'hex') then
    raise exception 'bad ticket' using errcode = '42501';
  end if;
  t := p_ticket::jsonb;
  if (t ->> 'exp')::bigint is null or (t ->> 'exp')::bigint < extract(epoch from now()) then
    raise exception 'ticket ended' using errcode = '42501', detail = 'expired';
  end if;
  v_keys := array(select jsonb_array_elements_text(t -> 'keys'));
  select * into act from private.staff_acts where fn = p_do;
  if act.fn is null or not (act.keys && (v_keys || case when cardinality(v_keys) > 0 then array['*'] else '{}' end)) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if act.writes and coalesce((t ->> 'ro')::boolean, true) then
    raise exception 'read only' using errcode = '42501';
  end if;
  if jsonb_typeof(a) <> 'object' then raise exception 'bad request' using errcode = '22023'; end if;

  select p.oid, p.proargnames as names, p.proargtypes::oid[] as types, p.pronargs as total, p.pronargdefaults as defaults,
         p.prorettype = 'void'::regtype as nothing
    into f from pg_catalog.pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.proname = p_do and p.prokind = 'f'
   order by p.pronargs desc limit 1;
  if f.oid is null then raise exception 'not on this server' using errcode = '42883'; end if;
  for i in 1 .. f.total loop
    n := f.names[i];
    if a ? n then
      v_list := v_list || case when v_list = '' then '' else ', ' end || format('%I => %s', n,
        case when f.types[i - 1] = 'jsonb'::regtype then format('nullif($1 -> %L, ''null'')', n)
             when f.types[i - 1] = 'text[]'::regtype then format('array(select jsonb_array_elements_text($1 -> %L))', n)
             else format('($1 ->> %L)::%s', n, format_type(f.types[i - 1], null)) end);
    elsif i <= f.total - f.defaults then
      raise exception 'missing %', n using errcode = '22023';
    end if;
  end loop;
  if exists (select 1 from jsonb_object_keys(a) k where not k = any (coalesce(f.names, '{}'))) then
    raise exception 'bad request' using errcode = '22023';
  end if;
  perform private.staff_check(p_do, a, v_keys);
  if p_do = 'admin_set_license' then -- keeps the admin's note as it is
    a := a || jsonb_build_object('p_note', (select license_note from public.shops where id = (a ->> 'p_shop')::uuid));
  end if;

  -- From here to the end of the act this transaction speaks for the developer,
  -- under the employee's own name.
  perform set_config('request.jwt.claims', json_build_object('email', t ->> 'email', 'role', 'authenticated')::text, true),
          set_config('gold.staff_mark', private.staff_mark(), true);
  if f.nothing then
    execute format('select public.%I(%s)', p_do, v_list) using a;
  else
    execute format('select to_jsonb(public.%I(%s))', p_do, v_list) into r using a;
  end if;
  perform set_config('gold.staff_mark', '', true), set_config('request.jwt.claims', v_claims, true);
  return private.staff_trim(p_do, a, v_keys, r);
end $$;

-- ---------------------------------------------------------------- set up by the developer's own hub

create or replace function private.admin_staff_key(p_secret text) returns void
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  perform private.require_developer();
  if private.staff_acting() then raise exception 'not allowed' using errcode = '42501'; end if;
  if length(coalesce(p_secret, '')) not between 40 and 200 then raise exception 'bad secret' using errcode = '22023'; end if;
  select id into v from vault.secrets where name = 'hub_staff_secret';
  if v is null then perform vault.create_secret(p_secret, 'hub_staff_secret', 'checks the tickets of the hub staff');
  else perform vault.update_secret(v, p_secret); end if;
end $$;

-- The sign-in log; the developer's hub reads the table itself.
create or replace function private.admin_auth_events(p_limit int) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(to_jsonb(x)) from (
    select * from public.auth_events order by at desc limit least(greatest(coalesce(p_limit, 100), 1), 200)) x), '[]'::jsonb);
end $$;

create or replace function public.admin_staff_key(p_secret text) returns void
language sql security invoker set search_path = '' as $$ select private.admin_staff_key(p_secret); $$;
create or replace function public.admin_auth_events(p_limit int default 100) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_auth_events(p_limit); $$;
-- Called with no account: the ticket is the whole proof.
create or replace function public.staff_call(p_ticket text, p_sig text, p_do text, p_args jsonb default '{}') returns jsonb
language sql security definer set search_path = '' as $$ select private.staff_call(p_ticket, p_sig, p_do, p_args); $$;

revoke execute on function private.staff_mark(), private.staff_check(text, jsonb, text[]), private.staff_trim(text, jsonb, text[], jsonb),
  private.staff_call(text, text, text, jsonb) from public, anon, authenticated;
revoke execute on function private.staff_acting(), private.admin_staff_key(text), private.admin_auth_events(int),
  public.admin_staff_key(text), public.admin_auth_events(int), public.staff_call(text, text, text, jsonb) from public, anon;
grant execute on function private.staff_acting(), private.admin_staff_key(text), private.admin_auth_events(int),
  public.admin_staff_key(text), public.admin_auth_events(int) to authenticated;
grant execute on function public.staff_call(text, text, text, jsonb) to anon, authenticated;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 186 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
