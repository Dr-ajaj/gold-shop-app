# Dar Dahab - Supabase / قاعدة بيانات دار دهب

Project ref: `llzpjbbgmauobyykajtg` (dar-dahab)
URL: `https://llzpjbbgmauobyykajtg.supabase.co`

Anon (publishable) key - safe to ship in the client; protected by RLS. **Never commit `service_role`.**

```
anon (legacy JWT):  eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImxsenBqYmJnbWF1b2J5eWthanRnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU5ODIxMzIsImV4cCI6MjExMTU1ODEzMn0.mrrSMhj4K8sGJwcx7IB9LCqkx6IFkLn0p2rSnyzUfCk
publishable:        sb_publishable_sQ3bHS7aeIIlDioLahwEWQ_iJ3c8Qw_
```

## Migrations
`migrations/` holds the same SQL applied to the project (schema, functions/triggers, RLS + seed).

## Roles / الصلاحيات
- owner: everything + manages members / كل شيء + إدارة الفريق
- manager: full data access, no member management / كل البيانات بدون إدارة الأعضاء
- sales: insert sales, sale_payments, customers; reads only its own sales created today / يسجّل مبيعات وزبائن ويرى مبيعاته لليوم فقط
- viewer: read only / قراءة فقط

## Invite flow / الدعوة
Owner inserts a member row with the person's e-mail (`members`, user_id null). On first confirmed sign-in
(e-mail or Google) a trigger links `user_id` by e-mail match. Seeded owner is a placeholder:

```sql
update public.members set email = 'REAL_EMAIL' where email = 'owner@dardahab.local';
```
(If the person already signed in, the update links them immediately.)

### Invite code (QR) / رمز الدعوة
Owner: الموظفون → دعوة موظف (QR) registers a one-time code (7 days, `owner_create_invite`). The new person
signs up, confirms the e-mail, and types the code on «بانتظار الموافقة» (`redeem_invite`) → a join request of
that shop. The owner approves (staff role + optional access date) or rejects it from الموظفون → طلبات الانضمام
(`owner_join_requests` / `owner_approve_request` / `owner_reject_request`). Owners only ever see their own shop's
requests. Since `20261202600000_v132_owner_signup_requests.sql` the owner's list also holds every confirmed
account without a shop (not the developer, not rejected) as `source: 'signup'` (code requests are `'code'`);
approving / rejecting one creates its join request on the fly. Unconfirmed accounts are never listed. The
developer's pending list is unchanged.

## Minimum app build / أقل إصدار مسموح
`app_config.min_build` (0 = off). Apps register their build per session (`register_client`); writes to shop data
from an older or unregistered session fail with SQLSTATE `GS426` (old apps keep those writes queued on the device
and send them after updating). Reads still work. Developer sets it after a release:

```sql
select public.admin_set_min_build(12);   -- signed in as the developer; or as postgres:
update public.app_config set value = '12', updated_at = now() where key = 'min_build';
```

## Privacy mode / وضع الخصوصية
`shops.support_numbers_visible` (default `false`, `20261202800000_v134_privacy_mode.sql`). The owner switches it
in الإعدادات → الأمان والفريق → «الدعم الفني» (`owner_set_support_access`). Only an owner of that shop can change
it — the developer (even with an owner row), managers, staff and callers without a JWT are refused (42501, trigger
`shops_guard_support_access`). `access_status()` returns it; while it is `false` the app shows ★★★ instead of every
business number (money, weights, prices, profits, debts, totals, counts, charts) to the developer account and turns
off export / print / share for it. Owners and staff are never affected.
Since v1.35 the developer also sees no business list at all (sales, purchases, customers, debts, expenses, cash
close, activity, report rankings → one «البيانات مخفية» card; customer pickers list nobody) and the app refuses his
writes («مخفي بطلب صاحب المحل»). `20261202900000_v135_hide_developer_member.sql` (already live) hides the developer's
member row from owners / managers (`members_select`) and lets only the developer change or remove it
(`members_guard_developer`).

**Limitation:** this hides the numbers in the app only. Whoever owns the Supabase project can still read the raw
tables (sales, purchases, debts…) from the Supabase dashboard / SQL editor.

## Local SQL tests
`supabase/tests/run.sh` applies all migrations to a throwaway local Postgres and runs the scenario tests.

## Email auth
Enabled by default (Dashboard > Authentication > Providers > Email). Keep "Confirm email" ON: linking requires a confirmed e-mail.

## Google sign-in - setup / تفعيل الدخول بحساب Google
EN:
1. Google Cloud Console > APIs & Services > OAuth consent screen: configure (External), add the app name and support e-mail.
2. Credentials > Create credentials > OAuth client ID > type "Web application".
3. Authorized redirect URI: `https://llzpjbbgmauobyykajtg.supabase.co/auth/v1/callback`. Authorized JavaScript origins: the app's site URL.
4. Copy the Client ID and Client Secret.
5. Supabase Dashboard > Authentication > Providers > Google: enable, paste Client ID + Secret, save.
6. Authentication > URL Configuration: set Site URL and add `app.goldshop://login-callback` to **Additional Redirect URLs** (the app's deep link; registered in Info.plist and AndroidManifest).
7. In the app: set `"google_enabled": true` in `shops/<shop>/shop.json` (the button is hidden otherwise). Check `GET /auth/v1/settings` shows `external.google: true`.

AR:
1. في Google Cloud Console > APIs & Services > OAuth consent screen: أعدّ الشاشة (External) مع اسم التطبيق وبريد الدعم.
2. Credentials > Create credentials > OAuth client ID > نوع "Web application".
3. أضف Authorized redirect URI: `https://llzpjbbgmauobyykajtg.supabase.co/auth/v1/callback` وضع رابط التطبيق في Authorized JavaScript origins.
4. انسخ Client ID و Client Secret.
5. في Supabase: Authentication > Providers > Google: فعّله والصق القيمتين واحفظ.
6. في Authentication > URL Configuration: ضع Site URL وروابط إعادة التوجيه للتطبيق.
7. في التطبيق: `supabase.auth.signInWithOAuth({ provider: 'google' })`.
