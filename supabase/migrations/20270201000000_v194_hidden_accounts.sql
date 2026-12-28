-- v194 — a hidden account, and the copy's kind for «حول التطبيق» (2026-12-28).
--
-- 1. public.hidden_accounts: e-mails kept on the server but never shown to the
--    shop's people, the same way as the developer's e-mail (v135, v191). The
--    first one is the test owner `owner@saudi.test` on gold-saudi, kept for
--    the Al-Joud trial (not deleted). private.is_developer_email() now also
--    answers true for these, so every place that already hides the developer
--    hides them too: the staff list (members_select), presence, the staff
--    chat and its contacts (chat_allowed), devices, sign-out lists, join and
--    signup requests, support lines. Their member row can then be changed or
--    removed by the developer only (v135 guard), and no invite can reach them.
--    It gives NO developer rights: private.is_developer() still reads
--    public.developers alone.
-- 2. activity_log: a hidden account's lines (and lines about its member row)
--    are read by that account itself and the developer only.
-- 3. private.license_json(): + 'plan' (shops.plan: trial / basic / full …),
--    so the app can say «تجريبية» / «مدفوعة شهرية» / «مدفوعة دائمة».
-- 4. server_version() = 194.
--
-- To show the account again: delete from public.hidden_accounts where email = 'owner@saudi.test';
-- Deletes nothing. Safe to run twice. Not applied automatically. For gold-saudi
-- after v193.

create table if not exists public.hidden_accounts (
  email text primary key check (email = lower(email)),
  note text not null default '',
  created_at timestamptz not null default now()
);
alter table public.hidden_accounts enable row level security;
revoke all on public.hidden_accounts from public, anon, authenticated;

create or replace function private.is_hidden_email(p_email text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.hidden_accounts h where h.email = lower(trim(p_email)));
$$;

create or replace function private.is_developer_email(p_email text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.developers d where d.email = lower(trim(p_email)))
      or private.is_hidden_email(p_email);
$$;

-- ---------- 2. activity log ----------
drop policy if exists activity_log_hidden on public.activity_log;
create policy activity_log_hidden on public.activity_log as restrictive for select to authenticated
  using (user_id = (select auth.uid()) or private.is_developer()
    or not (private.is_hidden_email(email)
      or private.is_hidden_email(coalesce(details->'new'->>'email', details->'old'->>'email'))));

-- ---------- 3. the plan with the license ----------
create or replace function private.license_json(p_shop uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('shop_id', s.id, 'name_ar', s.name_ar, 'customer_no', s.customer_no,
    'type', s.license_type, 'until', s.license_until, 'active', s.license_active,
    'note', case when private.is_developer() then s.license_note else null end,
    'paused', s.license_paused, 'owner_message', s.owner_message,
    'lock_grace_until', case when private.is_developer() then s.lock_grace_until else null end,
    'active_theme', case when private.is_developer() then s.active_theme else null end,
    'plan', s.plan,
    'members_used', (select count(*) from public.members m where m.shop_id = s.id and m.active and not m.blocked_by_developer))
  from public.shops s where s.id = p_shop;
$$;

-- ---------- 1. the test owner, only where that account is there already ----------
-- (a new shop's server is made before any account, so it is never hidden there
-- by this file, and tool/server_setup.py can still name it as the owner.)
insert into public.hidden_accounts (email, note)
select 'owner@saudi.test', 'test owner, kept for the Al-Joud trial'
where exists (select 1 from auth.users u where lower(u.email) = 'owner@saudi.test')
on conflict (email) do nothing;

create or replace function public.server_version() returns int
language sql immutable set search_path = '' as $$ select 194 $$;
revoke all on function public.server_version() from public, anon;
grant execute on function public.server_version() to authenticated;
notify pgrst, 'reload schema';
