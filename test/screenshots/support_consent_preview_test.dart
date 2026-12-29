/// Preview pictures of «دخول الدعم بموافقة المحل» (v199) for مجوهرات الجود:
/// the owner's prompt over the home screen, the pause screen, and the
/// developer's waiting screen. Skipped in the normal run; generate with:
///
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/support flutter test --run-skipped --tags screenshots test/screenshots/support_consent_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/support_consent/support_gate.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _loadFonts() async {
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  const plex = ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf'];
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': plex,
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
    for (final f in ['Roboto', 'FlutterTest', 'Ahem', 'sans-serif', 'system-ui', 'Segoe UI', 'Arial', 'Noto Sans', 'Noto Sans Arabic']) f: plex,
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(File(p).readAsBytes().then(ByteData.sublistView));
    }
    try {
      await loader.load();
    } catch (_) {}
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 3; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  ShopConfig config(bool dark) => ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester t, String name) async {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> pump(WidgetTester t, Widget home, {required bool dark, required SupportConsentService support, AuthState? as, Size size = const Size(390, 844), Role? role = Role.owner, bool animate = false}) async {
    final shop = config(dark);
    // A Syrian shop on the Saudi base, as main() sets it.
    HomeShop.saudi = shop.saudiBase;
    HomeShop.country = shop.country;
    Terms.saudi = HomeShop.saudiByDefault;
    AppMarket.current = Market.syria;
    addTearDown(() {
      HomeShop.saudi = Terms.saudi = false;
      HomeShop.country = '';
      AppMarket.current = Market.syria;
    });
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final b = FakeBackend(signedInAs: role, seed: false);
    if (as != null) b.auth.publish(as);
    final until = b.clock.now().add(const Duration(days: 5));
    final ymd = '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
    b.license.set(LicenseState(info: LicenseInfo(type: LicenseType.until, until: ymd, plan: 'trial'), checkedAt: b.clock.now()));
    // A day of prices for the chart.
    for (var i = 1; i <= 24; i++) {
      final s = 16650.0 - 140 * (i % 7) + 9 * i;
      b.snapshotsT.add(PriceSnapshot(id: 'h$i', takenAt: b.clock.now().subtract(Duration(hours: i)), source: PriceSourceKind.spToday,
          gold: {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: s - 300, sypSell: s)}));
    }
    b.snapshotsT.add(PriceSnapshot(id: 's', takenAt: b.clock.now(), source: PriceSourceKind.spToday,
        gold: const {24: KaratPrice(usdBuy: 102.4, usdSell: 104.1, sypBuy: 18690, sypSell: 19030), 22: KaratPrice(usdBuy: 94, usdSell: 95.4), 21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650), 18: KaratPrice(usdBuy: 77, usdSell: 81, sypBuy: 14000, sypSell: 14270)}));
    b.snapshotsT.add(PriceSnapshot(id: 'f', takenAt: b.clock.now(), source: PriceSourceKind.telegram, fx: const FxRate(buy: 110, sell: 112)));
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => '')),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            appVersionProvider.overrideWithValue('1.3.40'),
            supportConsentProvider.overrideWithValue(support),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: !animate),
              child: Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            ),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
  }

  const gate = SupportGate(child: Scaffold(body: SalesScreen()));
  testWidgets('owner: the request', (t) async {
    await pump(t, gate, dark: false, support: FakeSupportConsent(initial: const SupportConsentState(on: true, ask: SupportAsk(id: 'r1'))));
    await save(t, 'support_prompt_owner');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('the shop paused while support works', (t) async {
    await pump(t, gate, dark: false, support: FakeSupportConsent(initial: const SupportConsentState(on: true, paused: true)));
    await save(t, 'support_pause');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('the developer waits', (t) async {
    await pump(t, gate, dark: false, as: const AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@x.test', role: Role.owner, isDeveloper: true, memberId: 'm0')),
        support: FakeSupportConsent(developer: true));
    await save(t, 'support_developer_waiting');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('the developer: the shop said no', (t) async {
    final svc = FakeSupportConsent(developer: true);
    await pump(t, gate, dark: false, as: const AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@x.test', role: Role.owner, isDeveloper: true, memberId: 'm0')),
        support: svc);
    // The shop's «رفض» reaches his next look.
    svc.current = const SupportConsentState(on: true, developer: true, id: 'r', status: SupportStatus.rejected);
    await t.pump(supportWaitPollEvery);
    await save(t, 'support_developer_rejected');
    await t.pumpWidget(const SizedBox());
  });
}
