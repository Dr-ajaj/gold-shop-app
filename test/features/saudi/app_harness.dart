/// The whole Saudi app on sample data, at a real phone size.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart' show AppFonts;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/tools/price_alert_strip.dart';
import 'package:material_ui/material_ui.dart';

class _NoBio implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 500));
  }
}

/// The app's real fonts, so a text is as wide as on a phone (the body font
/// stands in for the phone's own one).
Future<void> loadFonts() async {
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  const body = ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf'];
  final families = {
    for (final f in [AppFonts.body, 'Roboto', 'FlutterTest', 'Ahem']) f: body,
    AppFonts.heading: ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    AppFonts.numbers: ['assets/fonts/Montserrat-Variable.ttf'],
    'MaterialIcons': ['$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'],
  };
  for (final MapEntry(key: family, value: files) in families.entries) {
    final loader = FontLoader(family);
    for (final f in files) {
      if (File(f).existsSync()) loader.addFont(File(f).readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}

/// A common phone, sideways and upright.
const land = Size(915, 412), port = Size(412, 915);
const shot = ValueKey('screenshotRoot');

Future<ProviderContainer> pumpApp(WidgetTester t, Size size, {FakeBackend? backend, bool saudi = true, String assets = 'shops/dar_dahab', List<Override> more = const [], bool branches = false}) async {
  HomeShop.saudi = Terms.saudi = saudi;
  addTearDown(() => HomeShop.saudi = Terms.saudi = false);
  final shop = ShopConfig.fromJson('saudi_base', (jsonDecode(File('saudi/saudi_base/shop.json').readAsStringSync()) as Map).cast<String, Object?>(), dir: assets);
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  t.view.padding = const FakeViewPadding(top: 48);
  t.view.viewPadding = const FakeViewPadding(top: 48);
  addTearDown(t.view.reset);
  final now = DateTime.now();
  final shift = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(2026, 11, 5)).inDays;
  final f = backend ?? FakeBackend(clock: const SystemClock(), shiftDays: shift, showcase: saudi, openTools: true, signedInAs: Role.owner);
  if (!branches) f.branches = null;
  f.snapshotsT.clear();
  final gold = const WorldGoldParser().parse('{"spot_usd_oz": 4350}') as GoldOk;
  f.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: f.clock.now(), source: PriceSourceKind.world, gold: gold.byKarat));
  final prices = LivePricesService(settings: f.settings, snapshots: f.priceSnapshots, clock: f.clock, saudi: true, fetch: (_) async => '');
  final app = GoldShopApp(router: buildRouter(auth: f.auth));
  await t.pumpWidget(RepaintBoundary(
    key: shot,
    child: ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        priceAlertHitsProvider.overrideWithValue(const []),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        biometricProvider.overrideWithValue(_NoBio()),
        appVersionProvider.overrideWithValue('1.3.35'),
        updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
        dataBackendProvider.overrideWithValue(DataBackend.fake(f, prices: prices)),
        ...more,
      ],
      child: MediaQuery.fromView(
        view: t.view,
        child: Builder(builder: (c) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: app)),
      ),
    ),
  ));
  await settle(t);
  return ProviderScope.containerOf(t.element(find.byType(GoldShopApp)));
}

