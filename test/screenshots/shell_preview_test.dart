/// Preview pictures of the Saudi-base shell for مجوهرات الجود (shops/al_joud):
/// the desktop rail open and folded, the phone held sideways with its rail,
/// the phone upright with the date and net in the header, and the month's
/// summary. Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/shell flutter test --run-skipped --tags screenshots test/screenshots/shell_preview_test.dart
///
/// PREVIEW_TAG names the set (before / after).
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart' show AppFonts;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/tools/price_alert_strip.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart' show loadFonts;

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 500));
  }
}

const _shot = ValueKey('screenshotRoot');
const _desktop = Size(1440, 900), _land = Size(915, 412), _port = Size(412, 915);

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/shell';
  final tag = Platform.environment['PREVIEW_TAG'] ?? 'after';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  final shop = ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await loadFonts();
    // The test's own fallback names: plain text (the rail's labels) in the body font.
    const plex = ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf'];
    for (final f in ['sans-serif', 'system-ui', 'Segoe UI', 'Arial', 'Noto Sans', 'Noto Sans Arabic', '.SF UI Text', 'Helvetica']) {
      final l = FontLoader(f);
      for (final p in plex) {
        l.addFont(File(p).readAsBytes().then(ByteData.sublistView));
      }
      await l.load();
    }
  });

  Future<void> save(WidgetTester t, String name) async {
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/${name}_$tag.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> pump(WidgetTester t, Size size, {bool freeIos = false}) async {
    // A Syrian shop on the Saudi base, as main() sets it.
    HomeShop.saudi = shop.saudiBase;
    HomeShop.country = shop.country;
    Terms.saudi = HomeShop.saudiByDefault;
    AppMarket.current = Market.syria;
    // Plain text in the bundled font (as the web app draws it), not the
    // test's blank one.
    AppFonts.browser = true;
    addTearDown(() {
      AppFonts.browser = false;
      HomeShop.saudi = Terms.saudi = false;
      HomeShop.country = '';
      AppMarket.current = Market.syria;
    });
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    final phone = size != _desktop;
    if (phone) {
      t.view.padding = const FakeViewPadding(top: 48);
      t.view.viewPadding = const FakeViewPadding(top: 48);
    }
    addTearDown(t.view.reset);
    final now = DateTime.now();
    final shift = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026, 11, 5)).inDays;
    final f = FakeBackend(clock: const SystemClock(), shiftDays: shift, openTools: true, signedInAs: Role.owner);
    f.branches = null;
    final prices = LivePricesService(settings: f.settings, snapshots: f.priceSnapshots, clock: f.clock, fetch: (_) async => '');
    await t.pumpWidget(RepaintBoundary(
      key: _shot,
      child: ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(shop),
          priceAlertHitsProvider.overrideWithValue(const []),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
          appVersionProvider.overrideWithValue('1.3.40'),
          updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
          dataBackendProvider.overrideWithValue(DataBackend.fake(f, prices: prices)),
          // An Android phone / Windows: no «مجانية» badge (the free iOS build's).
          if (!freeIos) freeVersionServiceProvider.overrideWithValue(_NoFreeBuild()),
        ],
        child: MediaQuery.fromView(
          view: t.view,
          child: Builder(builder: (c) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: GoldShopApp(router: buildRouter(auth: f.auth)))),
        ),
      ),
    ));
    await _settle(t);
  }

  final fold = find.byKey(const ValueKey('railFold'));

  testWidgets('desktop home, rail open and folded', (t) async {
    await pump(t, _desktop);
    await save(t, 'desktop_rail_open');
    if (fold.evaluate().isEmpty) return;
    await t.tap(fold);
    await _settle(t);
    await save(t, 'desktop_rail_folded');
    await t.tap(fold); // back open for the next run (kept on the device)
    await _settle(t);
  });

  testWidgets('desktop: «المعروضات» from the rail', (t) async {
    await pump(t, _desktop);
    final rail = find.descendant(of: find.byKey(const ValueKey('desktopPanel')), matching: find.text('المعروضات'));
    if (rail.evaluate().isEmpty) return;
    await t.tap(rail);
    await _settle(t);
    await save(t, 'desktop_rail_pieces');
  });

  testWidgets('phone sideways with the rail', (t) async {
    await pump(t, _land);
    await save(t, 'land_home');
  });

  testWidgets('phone sideways, free iOS build (the badge takes room)', (t) async {
    await pump(t, _land, freeIos: true);
    await save(t, 'land_home_ios_free');
  });

  testWidgets('phone upright: header with the date and net, and the summary', (t) async {
    await pump(t, _port);
    await save(t, 'port_home');
    final net = find.byKey(const ValueKey('periodNet'));
    if (net.evaluate().isEmpty) return;
    await t.tap(find.text('شهري'));
    await _settle(t);
    await save(t, 'port_home_month');
    await t.tap(net);
    await _settle(t);
    await save(t, 'port_month_summary');
  });
}

class _NoFreeBuild implements FreeVersionService {
  @override
  bool get supported => false;
  @override
  Future<FreeExpiry?> expiry() async => null;
  @override
  Future<bool> renew() async => false;
}
