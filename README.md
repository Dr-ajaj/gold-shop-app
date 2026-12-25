# gold-shop-app

تطبيق حسابات محلات الدهب — نسخة واحدة بتنبني لكل محل باسمه وشعاره وألوانه (white-label).
عربي من اليمين لليسار، لـ iPhone وiPad وAndroid وWindows. الزبون رقم 1: **دار دهب** (عبد الرحمن).

White-label accounts app for gold shops (Arabic, RTL) built with Flutter for iOS, iPadOS,
Android and Windows. One codebase; each shop is a folder under `shops/` (Syria) or `saudi/` (Saudi Arabia) selected at build
time with `--dart-define=SHOP=<shop_id>`. Customer #1: Dar Dahab.

## Folder map

| Path | What |
|---|---|
| `lib/` | Flutter app: entry (`main.dart`), shop config, theme, router, screens (`lib/src/features/*`) |
| `packages/gold_core/` | Pure Dart core (no Flutter): sale formulas, totals, Arabic weight reading, `parseNum`, payments, SYP display, price model, Telegram FX parser, sp-today parser interface. Ported exactly from the owner's original page. |
| `shops/<shop_id>/` | A Syrian shop (Dar Dahab): `shop.json`, `logo.png`, `logo_mask.png` (mask for the gold shimmer) |
| `saudi/saudi_base/` | The Saudi base: the program to go back to, no customer's ([saudi/README.md](saudi/README.md)) |
| `saudi/<shop_id>/` | One folder per Saudi customer, same files as above |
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

- `SHOP` — folder under `shops/` or `saudi/` (default `dar_dahab`).
- `SUPABASE_URL` — optional override of `supabase_url` in shop.json.
- `SUPABASE_ANON_KEY` — never committed; passed at build time (CI secret). Without it the app starts without a backend.
- Android release signing reads `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`) when present, otherwise debug signing. Never commit it.
- Version/build number: `version:` in `pubspec.yaml` (`1.0.0+N`).

## How to add a shop / إضافة محل جديد

**Quick: name, logo, icon, colours**

```sh
python3 tool/new_shop.py my_shop --name "اسم المحل" --name-en "My Shop" --logo logo.png --no 2 \
  --color primary=#0F6B4F          # optional, any colour of shop.json; --icon emblem.png for a wordy logo
dart tool/shop_identity.dart my_shop   # before a local build; the release workflows do it themselves
flutter build apk --dart-define=SHOP=my_shop      # with SHOP=my_shop in the environment too
```

The first command writes `saudi/my_shop/`, or `shops/my_shop/` with `--country SY`; colours that would be hard to read are refused. `country` is `SA` (the default: riyals, Saudi payment methods, drafts, display pieces) or `SY`. The app opens only after `supabase_url` and `supabase_anon_key` are filled in with the customer's own server. After running `shop_identity.dart` for another shop, run it for `dar_dahab` again before committing.

**Its server**

`python3 tool/server_setup.py my_shop --owner <e-mail>` writes one SQL file for the customer's own new project: [supabase/README.md](supabase/README.md), «A new shop's server».

**Trial copy (Android)**

`--dart-define=TRIAL=true` builds a shop's app on sample data with no server; `.github/workflows/trial-apk.yml` makes one of `saudi/saudi_base`.

**Deep: a different interface for one customer**

Put the customer's screens in `lib/shops/my_shop/` (a Saudi one: `lib/shops/saudi/my_shop/`) and add one line to `lib/shops/registry.dart`. Any of login, home, reports, customers, settings, workshop and the bottom bar can be replaced; the rest stay the template's. Data and the calculation (`gold_core`) are shared, and other customers' apps are not affected.

بالعربي: أمر واحد يصنع مجلد المحل من الاسم والشعار والألوان، والسعودي منها في `saudi/` بعيداً عن دار دهب. ومن يريد واجهة مختلفة تُكتب شاشاته في `lib/shops/<المحل>/` ويُضاف سطر واحد في `registry.dart`، ويبقى الباقي والحسبة كما هي.
