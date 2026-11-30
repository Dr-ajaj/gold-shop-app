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
