# gold-shop-app

تطبيق حسابات محلات الدهب — نسخة واحدة بتنبني لكل محل باسمه وشعاره وألوانه (white-label).
عربي من اليمين لليسار، لـ iPhone وiPad وAndroid وWindows. الزبون رقم 1: **دار دهب** (عبد الرحمن).

White-label accounts app for gold shops (Arabic, RTL) built with Flutter for iOS, iPadOS,
Android and Windows. One codebase; each shop is a folder under `shops/` selected at build
time with `--dart-define=SHOP=<shop_id>`. Customer #1: Dar Dahab.

## Folder map

| Path | What |
|---|---|
| `lib/` | Flutter app: entry (`main.dart`), shop config, theme, router, screens (`lib/src/features/*`) |
| `packages/gold_core/` | Pure Dart core (no Flutter): sale formulas, totals, Arabic weight reading, `parseNum`, payments, SYP display, price model, Telegram FX parser, sp-today parser interface. Ported exactly from the owner's original page. |
| `shops/<shop_id>/` | Per-shop config: `shop.json`, `logo.png`, `logo_mask.png` (mask for the gold shimmer) |
| `assets/fonts/` | Bundled fonts: IBM Plex Sans Arabic, Noto Naskh Arabic, Montserrat (OFL) |
| `supabase/` | Database schema, RLS, triggers, seed |
| `.github/` , `distribution/` | CI, release builds, download site |
| `android/ ios/ windows/ macos/` | Platform projects |

## Build / run

```sh
flutter pub get
flutter run --dart-define=SHOP=dar_dahab --dart-define=SUPABASE_ANON_KEY=<anon key>
flutter build apk --dart-define=SHOP=dar_dahab --dart-define=SUPABASE_ANON_KEY=<anon key>
dart test packages/gold_core      # core formulas (incl. the reference PDF figures)
flutter test                      # app tests
```

- `SHOP` — folder under `shops/` (default `dar_dahab`).
- `SUPABASE_URL` — optional override of `supabase_url` in shop.json.
- `SUPABASE_ANON_KEY` — never committed; passed at build time (CI secret). Without it the app starts without a backend.
- Android release signing reads `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) when present, otherwise debug signing. Never commit it.
- Version/build number: `version:` in `pubspec.yaml` (`1.0.0+N`).

## How to add a shop / إضافة محل جديد

1. Copy `shops/dar_dahab/` to `shops/<new_id>/` (lowercase, underscores).
2. Edit `shop.json`: `name_ar`, `name_en`, `customer_no`, `owner`, `tagline_ar`, `colors` (same token names as the prototype's CSS: `bg card line text label value primary primary_press soft danger ok`), `supabase_url`.
3. Replace `logo.png` (shown on login) and `logo_mask.png` (white-on-transparent shape used for the gold shimmer). 480×344 recommended.
4. Add `- shops/<new_id>/` under `flutter: assets:` in `pubspec.yaml`.
5. Build with `--dart-define=SHOP=<new_id>` (the Android app name is taken from `name_ar` automatically).

بالعربي: انسخ مجلد `dar_dahab`، غيّر الاسم والألوان والشعار بـ `shop.json`، ضيف سطر المجلد بـ `pubspec.yaml`، وابنِ بـ `SHOP=<اسم المجلد>`.
