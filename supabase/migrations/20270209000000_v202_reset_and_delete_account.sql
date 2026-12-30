-- v202 — «تصفير كامل» is the developer's alone, and «حذف الحساب» in the hub (2026-12-29).
--
-- The developer's ask: hide «تصفير كامل» from the shop's people, the owner
-- included, and keep it for himself (in the shop app and in «القاعدة»); and
-- a «حذف الحساب» button in «القاعدة» for one member of a shop.
--
-- * storage_reset(shop, confirm): same body as v188, but only the developer
--   may call it (was owner or developer). An owner calling it, even directly,
--   gets 42501. Hub employees still have no way to it (not in staff_acts).
-- * admin_delete_member_account(member): developer only. Deletes the member
--   row (its chats, sessions and branch rows go with it, as before) and the
--   sign-in account in auth.users when that account is not in any other
--   shop. Refuses: the developer's own account and any developer / hidden
--   e-mail (42501 hint own_account / developer_account), the shop's last
--   active owner while no other active owner exists (22023 hint last_owner),
--   a member that is not there (P0002). Writes one line in the shop's
--   activity_log (entity 'account'). Not in private.staff_acts: the
--   developer's alone, as v195's admin_set_member_access.
-- * admin_create_member_account(member, password): developer only. For a
--   member added by e-mail who never signed up (members.user_id is null):
--   makes the sign-in account on the server, e-mail already confirmed, with
--   the developer's password (bcrypt, as GoTrue writes it and as v133's
--   admin_set_password does), and links the member to it, so he signs in at
--   once. Needed because the app's sign-up refuses test domains (.demo,
--   .test). Refuses: a member that is not there (P0002), one already linked
--   (22023 hint linked), an e-mail that already has an account on the server,
--   confirmed or not (22023 hint account_exists: use «غيّر كلمة السر» or
--   «أكّد بريده»), the developer's own and any developer / hidden e-mail
--   (42501 hint own_account / developer_account), a password under 6
--   characters (22023 weak_password). The password is never logged, kept in
--   clear or returned. One line in the shop's activity_log (entity
--   'account', action 'add'). Not in private.staff_acts.
-- * admin_delete_device(device, approval): developer only, «حذف» in the
--   hub's «الأجهزة». Give one of the two: p_device (a row of admin_devices,
--   protection off) deletes that device record, with its approvals in every
--   shop; p_approval (a row of admin_shop_devices, protection on) deletes
--   that approval, and the device record too once no other shop has an
--   approval for it. Sessions that named the device are cleared to «no
--   device» (no dangling id). Nobody is signed out: the device signs in
--   again as a new one (pending where the protection is on). A block goes
--   with the deleted record: the hub warns before deleting a blocked
--   device. Other ids of the same phone (same hardware) keep their own block,
--   so a reinstall there is still blocked. Refuses: neither or both given
--   (22023), the developer's own device in this session (42501 hint
--   own_device), a device or approval not there (P0002). One line per shop
--   in activity_log (entity 'device'). Not in private.staff_acts.
-- * «اطلب الموافقة من الدعم» (2026-12-30): a device waiting for approval
--   sends the developer a request (device_help_request / device_help_state,
--   hub admin_device_requests), one per 5 minutes and 3 a day; see section 5.
-- * Rings say what to open (section 6): support_push / support_chat_push carry
--   'open', the shop and the conversation; «قبول» rings the user with
--   «تم قبول طلبك، تفضل إلى المحادثة».
-- * server_version() = 202.
--
-- Deletes no data on install. Safe to run twice. Not applied automatically.
-- For gold-saudi after v201.

-- ---------------------------------------------------------------- 1. full reset: the developer only

create or replace function private.storage_reset(p_shop uuid, p_confirm text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare n int := 0; k int;
begin
  perform private.require_developer();
  if p_confirm is distinct from 'RESET' then raise exception 'confirm with RESET' using errcode = '22023'; end if;
  delete from public.transfers      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.opening_edits  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.branch_stock   where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.branch_of      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.branches       where shop_id = p_shop; get diagnostics k = row_count; n := n + k; -- a copy goes into an empty shop only
  delete from public.show_links     where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.price_targets  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_occasions where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sale_drafts    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.display_pieces where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.debt_payments  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sale_payments  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customer_debts where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.sales          where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.purchases      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.expenses       where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.cash_closes    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.stock_opening  where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.scrap_purchases where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.workshop_moves where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.shop_orders    where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.workshops      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.customers      where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  delete from public.price_snapshots where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  -- the change log is cleared by the developer only (he is the only caller now)
  delete from public.activity_log where shop_id = p_shop; get diagnostics k = row_count; n := n + k;
  insert into public.activity_log (shop_id, user_id, email, action, entity, details)
  values (p_shop, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'storage_reset', jsonb_build_object('rows', n));
  return jsonb_build_object('total', n);
end $$;

-- ---------------------------------------------------------------- 2. delete one member's account

create or replace function private.admin_delete_member_account(p_member uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare m public.members; v_uid uuid; v_auth boolean := false; v_other boolean := false;
begin
  perform private.require_developer();
  select * into m from public.members where id = p_member;
  if m.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  v_uid := coalesce(m.user_id, (select u.id from auth.users u where lower(u.email) = lower(m.email) limit 1));
  if v_uid is not distinct from (select auth.uid()) and v_uid is not null then
    raise exception 'own account' using errcode = '42501', hint = 'own_account';
  end if;
  if private.is_developer_email(m.email)
     or exists (select 1 from auth.users u where u.id = v_uid and private.is_developer_email(u.email)) then
    raise exception 'developer account' using errcode = '42501', hint = 'developer_account';
  end if;
  if m.role = 'owner' and m.active and not exists (
       select 1 from public.members o
        where o.shop_id = m.shop_id and o.id <> m.id and o.role = 'owner' and o.active) then
    raise exception 'last owner' using errcode = '22023', hint = 'last_owner';
  end if;

  delete from public.join_requests where shop_id = m.shop_id and (user_id = v_uid or lower(email) = lower(m.email));
  delete from public.members where id = m.id; -- members_log writes the row as it was

  -- The sign-in account goes only when no other shop on this server has it.
  v_other := exists (select 1 from public.members o where o.user_id = v_uid or lower(o.email) = lower(m.email));
  if v_uid is not null and not v_other then
    begin
      delete from auth.users where id = v_uid; -- identities, sessions and tokens go with it
      v_auth := found;
    exception when others then
      v_auth := false; -- the member row is gone either way; the account stays
    end;
  end if;

  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  values (m.shop_id, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'account', m.id,
          jsonb_build_object('email', m.email, 'role', m.role, 'account_deleted', v_auth));
  return jsonb_build_object('member_id', m.id, 'email', m.email, 'account_deleted', v_auth,
                            'other_shops', v_other);
end $$;

create or replace function public.admin_delete_member_account(p_member uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_delete_member_account(p_member); $$;

revoke execute on function private.admin_delete_member_account(uuid) from public, anon;
grant execute on function private.admin_delete_member_account(uuid) to authenticated;
revoke execute on function public.admin_delete_member_account(uuid) from public, anon;
grant execute on function public.admin_delete_member_account(uuid) to authenticated;

-- ---------------------------------------------------------------- 3. make a member's sign-in account

create or replace function private.admin_create_member_account(p_member uuid, p_password text)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare m public.members; v_email text; v_uid uuid := gen_random_uuid(); v_now timestamptz := now();
begin
  perform private.require_developer();
  select * into m from public.members where id = p_member for update;
  if m.id is null then raise exception 'member not found' using errcode = 'P0002'; end if;
  v_email := lower(trim(m.email));
  if v_email is null or v_email = '' then raise exception 'member has no e-mail' using errcode = '22023'; end if;
  if v_email = lower(trim(coalesce((select auth.jwt() ->> 'email'), ''))) then
    raise exception 'own account' using errcode = '42501', hint = 'own_account';
  end if;
  if private.is_developer_email(v_email) then
    raise exception 'developer account' using errcode = '42501', hint = 'developer_account';
  end if;
  if m.user_id is not null then
    raise exception 'member already has an account' using errcode = '22023', hint = 'linked';
  end if;
  if exists (select 1 from auth.users u where lower(u.email) = v_email) then
    raise exception 'account exists' using errcode = '22023', hint = 'account_exists';
  end if;
  if p_password is null or char_length(p_password) < 6 then
    raise exception 'weak_password' using errcode = '22023';
  end if;

  -- The same rows GoTrue writes for a confirmed e-mail sign-up. The empty
  -- tokens matter: GoTrue cannot read NULL there and the sign-in would fail.
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', v_uid, 'authenticated', 'authenticated', v_email,
          extensions.crypt(p_password, extensions.gen_salt('bf')), v_now,
          '{"provider":"email","providers":["email"]}'::jsonb, '{"email_verified":true}'::jsonb, v_now, v_now,
          '', '', '', '');
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (v_uid::text, v_uid,
          jsonb_build_object('sub', v_uid::text, 'email', v_email, 'email_verified', true, 'phone_verified', false),
          'email', v_now, v_now, v_now);

  -- on_auth_user_link_member has linked it already; this is the same link
  -- in case that trigger is not there.
  update public.members set user_id = v_uid where id = m.id and user_id is null;

  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  values (m.shop_id, (select auth.uid()), (select auth.jwt() ->> 'email'), 'add', 'account', m.id,
          jsonb_build_object('email', v_email, 'role', m.role, 'account_created', true));
  return jsonb_build_object('ok', true, 'member_id', m.id, 'user_id', v_uid, 'email', v_email);
end $$;

create or replace function public.admin_create_member_account(p_member uuid, p_password text) returns jsonb
language sql volatile security invoker set search_path = '' as $$ select private.admin_create_member_account(p_member, p_password); $$;

revoke execute on function private.admin_create_member_account(uuid, text) from public, anon;
grant execute on function private.admin_create_member_account(uuid, text) to authenticated;
revoke execute on function public.admin_create_member_account(uuid, text) from public, anon;
grant execute on function public.admin_create_member_account(uuid, text) to authenticated;

-- ---------------------------------------------------------------- 4. delete a device from «الأجهزة»

create or replace function private.admin_delete_device(p_device text, p_approval uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  a public.device_approvals; d public.client_devices; v_dev text; v_gone boolean := false;
  v_blocked boolean := false; v_n int := 0; v_shops uuid[];
begin
  perform private.require_developer();
  if (p_device is null) = (p_approval is null) then
    raise exception 'give a device or an approval' using errcode = '22023';
  end if;
  if p_approval is not null then
    select * into a from public.device_approvals where id = p_approval;
    if a.id is null then raise exception 'device not found' using errcode = 'P0002'; end if;
    v_dev := a.device_id;
  else
    v_dev := p_device;
  end if;
  select * into d from public.client_devices where device_id = v_dev for update;
  if d.device_id is null and a.id is null then raise exception 'device not found' using errcode = 'P0002'; end if;
  if exists (select 1 from public.client_sessions c
             where c.session_id = private.session_id() and c.device_id = v_dev) then
    raise exception 'own device' using errcode = '42501', hint = 'own_device';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('devices:' || coalesce(a.shop_id::text, v_dev), 0));

  -- Which shops get a line: those it had an approval in, or its person's.
  select array_agg(distinct x) into v_shops from (
    select y.shop_id x from public.device_approvals y
     where y.device_id = v_dev and (p_approval is null or y.id = p_approval)
    union
    select m.shop_id from public.members m
     where p_approval is null and d.user_id is not null and m.user_id = d.user_id) z;
  v_blocked := coalesce(d.blocked, false) or (a.id is not null and (a.status = 'blocked' or a.barred))
    or (p_approval is null and exists (select 1 from public.device_approvals y
          where y.device_id = v_dev and (y.status = 'blocked' or y.barred)));

  if p_approval is not null then
    delete from public.device_approvals where id = p_approval;
    get diagnostics v_n = row_count;
  else
    select count(*) into v_n from public.device_approvals where device_id = v_dev;
  end if;
  -- The record goes with its last approval (or at once from the plain list).
  if d.device_id is not null and (p_approval is null
       or not exists (select 1 from public.device_approvals y where y.device_id = v_dev)) then
    delete from public.client_devices where device_id = v_dev; -- its approvals go with it (on delete cascade)
    v_gone := found;
    update public.client_sessions set device_id = null where device_id = v_dev;
  end if;

  insert into public.activity_log (shop_id, user_id, email, action, entity, entity_id, details)
  select s, (select auth.uid()), (select auth.jwt() ->> 'email'), 'delete', 'device', a.id,
         jsonb_build_object('label', d.label, 'platform', d.platform, 'email', coalesce(d.email,
           (select m.email from public.members m where m.shop_id = a.shop_id and m.user_id = a.user_id limit 1)),
           'was_blocked', v_blocked, 'device_deleted', v_gone)
  from unnest(coalesce(v_shops, '{}'::uuid[])) s
  where exists (select 1 from public.shops x where x.id = s);
  return jsonb_build_object('ok', true, 'device_deleted', v_gone, 'approvals', v_n,
                            'was_blocked', v_blocked, 'shops', coalesce(to_jsonb(v_shops), '[]'::jsonb));
end $$;

create or replace function public.admin_delete_device(p_device text default null, p_approval uuid default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_delete_device(p_device, p_approval); $$;

revoke execute on function private.admin_delete_device(text, uuid) from public, anon;
grant execute on function private.admin_delete_device(text, uuid) to authenticated;
revoke execute on function public.admin_delete_device(text, uuid) from public, anon;
grant execute on function public.admin_delete_device(text, uuid) to authenticated;

-- None is a hub employee's act (v186: «clearing» has no way in).
delete from private.staff_acts where fn in ('storage_reset', 'admin_delete_member_account', 'admin_create_member_account',
                                         'admin_delete_device');

-- ---------------------------------------------------------------- 5. «اطلب الموافقة من الدعم» (2026-12-30)
-- A device waiting on «جهاز جديد بانتظار الموافقة» (the protection on) asks the
-- developer to look at it: his phone rings and the hub lists it under «طلبات
-- الأجهزة» (e-mail, time, shop, device, an optional one-line note). No chat.
-- «موافقة» / «رفض» there are the same admin_decide_device as «الأجهزة»; the
-- owner still cannot approve devices (bank-style, as before).
-- * device_help_request(note): the caller's own device in this session, every
--   shop where it waits. One send per 5 minutes and 3 per device per 24 hours
--   (54000 hint wait / too_many). Not waiting anywhere: 22023 hint not_pending;
--   no device id in this session: 22023 hint no_device.
-- * device_help_state(): when it was sent, when it may go again, how many are
--   left today (the screen's countdown after a restart).
-- * admin_device_requests(): the developer's list, the newest send per
--   waiting approval of the last 7 days. Hub employees: devices.decide.
-- * A decision on the approval (any way) closes its requests.

create table if not exists public.device_help_requests (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  approval_id uuid not null references public.device_approvals(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id text not null,
  email text,
  label text,
  platform text,
  note text check (length(note) <= 80),
  status text not null default 'open' check (status in ('open', 'approved', 'refused')),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists device_help_requests_device_idx on public.device_help_requests (device_id, created_at desc);
create index if not exists device_help_requests_open_idx on public.device_help_requests (shop_id, created_at desc) where status = 'open';
alter table public.device_help_requests enable row level security;
revoke all on public.device_help_requests from public, anon, authenticated;

-- Sends of one device by one person in the last 24 hours (one send may name
-- several shops: they share created_at).
create or replace function private.device_help_state_of(p_device text, p_user uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_last timestamptz; v_first timestamptz; v_n int; v_next timestamptz; v_status text;
begin
  select max(r.created_at), min(r.created_at), count(distinct r.created_at) into v_last, v_first, v_n
    from public.device_help_requests r
   where r.device_id = p_device and r.user_id = p_user and r.created_at > now() - interval '24 hours';
  select r.status into v_status from public.device_help_requests r
   where r.device_id = p_device and r.user_id = p_user order by r.created_at desc limit 1;
  v_next := case when v_n >= 3 then v_first + interval '24 hours'
                 when v_last is not null then v_last + interval '5 minutes' end;
  if v_next <= now() then v_next := null; end if;
  return jsonb_build_object('device', true, 'last_at', v_last, 'next_at', v_next,
    'left_today', greatest(0, 3 - coalesce(v_n, 0)), 'status', v_status,
    'wait_seconds', case when v_next is null then 0 else ceil(extract(epoch from v_next - now()))::int end);
end $$;

create or replace function private.device_help_device() returns text
language sql stable security definer set search_path = '' as $$
  select c.device_id from public.client_sessions c
   where c.session_id = private.session_id() and c.user_id = (select auth.uid()) and c.device_id is not null;
$$;

create or replace function private.device_help_state()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_dev text := private.device_help_device();
begin
  if (select auth.uid()) is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if v_dev is null then return jsonb_build_object('device', false, 'left_today', 0, 'wait_seconds', 0); end if;
  return private.device_help_state_of(v_dev, (select auth.uid()));
end $$;

create or replace function private.device_help_request(p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u uuid := (select auth.uid()); v_dev text := private.device_help_device(); st jsonb; n int;
  d public.client_devices;
  v_note text := nullif(left(regexp_replace(trim(coalesce(p_note, '')), '\s+', ' ', 'g'), 80), '');
begin
  if u is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if v_dev is null then raise exception 'no device in this session' using errcode = '22023', hint = 'no_device'; end if;
  perform pg_advisory_xact_lock(hashtextextended('device_help:' || v_dev, 0));
  st := private.device_help_state_of(v_dev, u);
  if (st ->> 'left_today')::int = 0 then
    raise exception 'too many requests' using errcode = '54000', hint = 'too_many', detail = st ->> 'wait_seconds';
  end if;
  if st ->> 'next_at' is not null then
    raise exception 'wait a little' using errcode = '54000', hint = 'wait', detail = st ->> 'wait_seconds';
  end if;
  select * into d from public.client_devices where device_id = v_dev;
  insert into public.device_help_requests (shop_id, approval_id, user_id, device_id, email, label, platform, note)
  select a.shop_id, a.id, u, v_dev, coalesce(d.email, (select auth.jwt() ->> 'email')), d.label, d.platform, v_note
    from public.device_approvals a
    join public.shop_device_rules r on r.shop_id = a.shop_id and r.enabled
    join public.members m on m.shop_id = a.shop_id and m.user_id = u and m.active
   where a.user_id = u and a.device_id = v_dev and a.status = 'pending';
  get diagnostics n = row_count;
  if n = 0 then raise exception 'this device is not waiting' using errcode = '22023', hint = 'not_pending'; end if;
  return private.device_help_state_of(v_dev, u) || jsonb_build_object('sent', n);
end $$;

-- The developer's «طلبات الأجهزة»: the newest send per approval still waiting.
create or replace function private.admin_device_requests()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform private.require_developer();
  return coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'approval_id', q.approval_id, 'shop_id', q.shop_id,
      'shop_name', q.shop_name, 'email', q.email, 'label', q.label, 'platform', q.platform, 'note', q.note,
      'role', q.role, 'created_at', q.created_at, 'times', q.times) order by q.created_at desc)
    from (select distinct on (r.approval_id) r.*, s.name_ar as shop_name, coalesce(m.role, 'owner') as role,
            (select count(distinct x.created_at) from public.device_help_requests x
              where x.approval_id = r.approval_id and x.created_at > now() - interval '24 hours') as times
            from public.device_help_requests r
            join public.shops s on s.id = r.shop_id
            join public.device_approvals a on a.id = r.approval_id and a.status = 'pending'
            left join public.members m on m.shop_id = r.shop_id and m.user_id = r.user_id
           where r.status = 'open' and r.created_at > now() - interval '7 days'
           order by r.approval_id, r.created_at desc) q), '[]'::jsonb);
end $$;

-- A decision on the approval, whoever made it, closes its requests.
create or replace function private.device_help_close() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status is distinct from old.status and new.status <> 'pending' then
    update public.device_help_requests set status = case when new.status = 'approved' then 'approved' else 'refused' end,
      decided_at = now() where approval_id = new.id and status = 'open';
  end if;
  return new;
end $$;
drop trigger if exists device_help_close on public.device_approvals;
create trigger device_help_close after update of status on public.device_approvals
  for each row execute function private.device_help_close();

-- Rings the developer (as v201 support_chat_push), the hub opens «طلبات الأجهزة».
create or replace function private.device_help_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'device', 'to', 'developer', 'open', 'device_requests',
      'text', left('طلب موافقة جهاز: ' || concat_ws(' · ', new.email, nullif(new.label, ''),
        case when new.note is not null then '«' || new.note || '»' end), 180),
      'tokens', '[]'::jsonb),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop the request
end $$;
drop trigger if exists device_help_push on public.device_help_requests;
create trigger device_help_push after insert on public.device_help_requests
  for each row execute function private.device_help_push();

create or replace function public.device_help_request(p_note text default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.device_help_request(p_note); $$;
create or replace function public.device_help_state() returns jsonb
language sql security invoker set search_path = '' as $$ select private.device_help_state(); $$;
create or replace function public.admin_device_requests() returns jsonb
language sql security invoker set search_path = '' as $$ select private.admin_device_requests(); $$;

do $$
declare f text;
begin
  foreach f in array array['device_help_state_of(text, uuid)', 'device_help_close()', 'device_help_push()'] loop
    execute format('revoke execute on function private.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['device_help_device()', 'device_help_state()', 'device_help_request(text)', 'admin_device_requests()'] loop
    execute format('revoke execute on function private.%s from public, anon', f);
    execute format('grant execute on function private.%s to authenticated', f);
  end loop;
  foreach f in array array['device_help_state()', 'device_help_request(text)', 'admin_device_requests()'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

insert into private.staff_acts (fn, keys, writes) values ('admin_device_requests', '{devices.decide}', false)
on conflict (fn) do update set keys = excluded.keys, writes = excluded.writes;

-- ---------------------------------------------------------------- 6. rings that open the right place (2026-12-30)
-- As v182 / v201, and each ring says what to open: 'open' (support /
-- device_requests) and the conversation ('member'), so a tap on the hub's
-- notification goes straight to that chat. The user's ring on «قبول» reads
-- «تم قبول طلبك، تفضل إلى المحادثة».

create or replace function private.support_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb := '[]'::jsonb;
begin
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  if new.from_developer then
    select coalesce(jsonb_agg(t.token), '[]'::jsonb) into toks from public.push_tokens t
     where t.shop_id = new.shop_id and exists (select 1 from public.members m
       where m.shop_id = new.shop_id and m.user_id = t.user_id and m.active and not m.blocked_by_developer
         and case when new.member_id is null then m.role = 'owner' else m.id = new.member_id end);
  end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'support',
      'to', case when new.from_developer then 'shop' else 'developer' end,
      'open', 'support', 'shop_uuid', new.shop_id, 'member', new.member_id,
      'text', left(new.body, 180), 'tokens', toks),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop the message
end $$;

create or replace function private.support_chat_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare url text; secret text; shop text; toks jsonb := '[]'::jsonb; dev boolean;
begin
  if tg_op = 'INSERT' and new.status = 'pending' then dev := true;
  elsif tg_op = 'UPDATE' and new.status = 'active' and old.status = 'pending' then dev := false;
  else return new; end if;
  select decrypted_secret into url from vault.decrypted_secrets where name = 'hub_push_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'hub_push_secret';
  select decrypted_secret into shop from vault.decrypted_secrets where name = 'hub_push_shop';
  if url is null or secret is null or shop is null then return new; end if;
  if not dev then
    select coalesce(jsonb_agg(t.token), '[]'::jsonb) into toks from public.push_tokens t
     where t.shop_id = new.shop_id and exists (select 1 from public.members m
       where m.shop_id = new.shop_id and m.user_id = t.user_id and m.active and not m.blocked_by_developer
         and case when new.member_id is null then m.role = 'owner' else m.id = new.member_id end);
  end if;
  perform net.http_post(
    url := url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-shop-secret', secret),
    body := jsonb_build_object('shop', shop, 'kind', 'support',
      'to', case when dev then 'developer' else 'shop' end,
      'open', 'support', 'shop_uuid', new.shop_id, 'member', new.member_id, 'request', dev,
      'title', case when dev then null else 'الدعم الفني' end,
      'text', case when dev then left('طلب محادثة دعم' || coalesce(': ' || new.subject, ''), 180)
                   else 'تم قبول طلبك، تفضل إلى المحادثة' end,
      'tokens', toks),
    timeout_milliseconds := 10000);
  return new;
exception when others then
  return new; -- a push must never stop the request
end $$;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 202 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
