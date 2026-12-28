import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/seasonal_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_cap.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_overlay.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart' show MemoryStore;
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

const _toggle = ValueKey('snowToggle');

/// The whole app (router, gates, theme) on the fake backend. Never
/// pumpAndSettle while snow falls (the ticker runs forever).
Future<FakeBackend> pumpApp(WidgetTester t, {Role? as, FakeBackend? backend, Size size = const Size(393, 852)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final fake = backend ?? FakeBackend(signedInAs: as);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        biometricProvider.overrideWithValue(_NoBiometric()),
        dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
        updateCheckerProvider.overrideWithValue(UpdateChecker(platformKey: 'ios', fetch: (_) async => throw const SocketException('offline'))),
      ],
      child: GoldShopApp(router: buildRouter(auth: fake.auth)),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
  return fake;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

final capPaint = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is SnowCapPainter);

ShopColors colorsOf(WidgetTester t) => Theme.of(t.element(find.byType(Scaffold).first)).extension<ShopTokens>()!.c;

void main() {
  group('parsing', () {
    test('theme ids', () {
      expect(SeasonalTheme.parse('winter'), SeasonalTheme.winter);
      expect(SeasonalTheme.parse(' Winter '), SeasonalTheme.winter);
      expect(SeasonalTheme.parse(null), isNull);
      expect(SeasonalTheme.parse(''), isNull);
      expect(SeasonalTheme.parse('summer'), isNull); // newer theme than this build: nothing
      expect(SeasonalTheme.winter.nameAr, 'ثيم الكريسماس ❄');
    });

    test('access_status and the developer license json', () {
      expect(AccessStatus.fromJson({'active_theme': 'winter'}).activeTheme, 'winter');
      expect(AccessStatus.fromJson({'active_theme': ''}).activeTheme, isNull);
      expect(AccessStatus.fromJson({}).activeTheme, isNull);
      expect(ShopLicense.fromJson({'shop_id': 's', 'active_theme': 'winter'}).activeTheme, 'winter');
      expect(ShopLicense.fromJson({'shop_id': 's'}).activeTheme, isNull);
    });

    test('winter palette: icy blue primary with white text, shop text colours kept', () {
      final w = SeasonalTheme.winter.palette(shop.colors);
      expect(w.primary, const Color(0xFF3F6E8C));
      expect(w.bg, const Color(0xFFEEF3F7));
      expect(w.card, const Color(0xFFFBFDFF));
      expect(w.line, const Color(0xFFCFDCE6));
      expect(w.onPrimary, Colors.white);
      expect(w.text, shop.colors.text);
      expect(shop.colors.onPrimary, shop.colors.text); // default look unchanged
      expect(buildShopTheme(shop.colors).extension<SeasonalDecor>(), isNull);
      expect(buildShopTheme(shop.colors, seasonal: SeasonalTheme.winter).extension<SeasonalDecor>()!.theme, SeasonalTheme.winter);
    });
  });

  group('store', () {
    test('persists the server theme and the switch; a new theme starts on', () async {
      final mem = MemoryStore();
      final s = SeasonalThemeStore(mem);
      await s.load();
      expect(s.current.active, isNull);
      expect(s.current.enabled, isTrue);
      await s.setActive('winter');
      await s.setEnabled(false);
      expect(s.current.shown, isNull);

      final again = SeasonalThemeStore(mem); // app restart, offline
      await again.load();
      expect(again.current.active, 'winter');
      expect(again.current.enabled, isFalse);
      await again.setActive('winter'); // same theme: switch kept
      expect(again.current.enabled, isFalse);
      await again.setActive(null); // developer ended it
      expect(again.current.active, isNull);
      await again.setActive('winter'); // started again later: on
      expect(again.current.enabled, isTrue);
      expect(again.current.shown, 'winter');
    });
  });

  group('switch visibility', () {
    testWidgets('owner: no switch without a theme; switch only (no picker) while active; gone when ended', (t) async {
      // 430 wide: the test font draws every glyph as a 12 px square.
      final f = await pumpApp(t, as: Role.owner, size: const Size(430, 900));
      expect(find.byKey(_toggle), findsNothing);
      expect(find.byType(SnowField), findsNothing);
      expect(colorsOf(t).primary, shop.colors.primary);
      expect(find.byType(SnowCap), findsWidgets);
      expect(capPaint, findsNothing);

      await f.seasonalTheme.setActive('winter'); // access_status answered 'winter'
      await settle(t);
      expect(find.byKey(_toggle), findsOneWidget);
      expect(find.text('ثلج'), findsOneWidget);
      expect(find.text(SeasonalTheme.winter.nameAr), findsNothing); // no theme picker
      expect(find.byType(SnowField), findsOneWidget);
      expect(colorsOf(t).primary, const Color(0xFF3F6E8C));
      expect(capPaint, findsWidgets);

      await t.tap(find.byKey(_toggle)); // owner turns it off on this device
      await settle(t);
      expect(f.seasonalTheme.current.enabled, isFalse);
      expect(find.byKey(_toggle), findsOneWidget);
      expect(find.byType(SnowField), findsNothing);
      expect(colorsOf(t).primary, shop.colors.primary);
      await t.tap(find.byKey(_toggle));
      await settle(t);
      expect(find.byType(SnowField), findsOneWidget);

      await f.seasonalTheme.setActive(null); // developer ended it
      await settle(t);
      expect(find.byKey(_toggle), findsNothing);
      expect(find.byType(SnowField), findsNothing);
      expect(colorsOf(t).primary, shop.colors.primary);
      expect(capPaint, findsNothing);
    });

    testWidgets('staff sees the same switch; desktop header too', (t) async {
      final f = FakeBackend(signedInAs: Role.sales);
      await f.seasonalTheme.setActive('winter');
      await pumpApp(t, backend: f, size: const Size(1280, 800));
      await settle(t);
      expect(find.byKey(_toggle), findsOneWidget);
      expect(find.byType(SnowField), findsOneWidget);
    });

    testWidgets('owners cannot switch themes on the server', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      expect(() => f.admin.setTheme(FakeAdminRepository.shopId, 'winter'), throwsA(isA<DataException>()));
      expect(f.admin.themeCalls, isEmpty);
    });

    testWidgets('the app re-asks the server every 5 minutes', (t) async {
      final f = await pumpApp(t, as: Role.owner);
      final before = f.license.refreshes;
      await t.pump(const Duration(minutes: 5, seconds: 1));
      expect(f.license.refreshes, before + 1);
    });
  });

  group('developer panel', () {
    testWidgets('«الثيمات»: switch on / off calls admin_set_theme; his own app follows', (t) async {
      final b = FakeBackend()..auth.signInAsDeveloper();
      await pumpApp(t, backend: b, size: const Size(500, 2400));
      await settle(t);
      expect(find.byType(AdminScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('themesCard')), findsOneWidget);
      expect(find.text('ثيم الكريسماس ❄'), findsOneWidget);
      expect(find.byKey(_toggle), findsNothing);

      await t.tap(find.descendant(of: find.byKey(const ValueKey('theme_winter')), matching: find.byType(Switch)));
      await settle(t);
      expect(b.admin.themeCalls, [(FakeAdminRepository.shopId, 'winter')]);
      expect(b.admin.activeTheme, 'winter');
      expect(b.seasonalTheme.current.active, 'winter');
      expect(find.byKey(_toggle), findsOneWidget); // developer gets the switch too
      expect(find.byType(SnowField), findsOneWidget);

      await t.tap(find.descendant(of: find.byKey(const ValueKey('theme_winter')), matching: find.byType(Switch)));
      await settle(t);
      expect(b.admin.themeCalls.last, (FakeAdminRepository.shopId, null));
      expect(b.seasonalTheme.current.active, isNull);
      expect(find.byKey(_toggle), findsNothing);
      expect(find.byType(SnowField), findsNothing);
      await t.pump(const Duration(seconds: 5)); // toasts
    });
  });

  group('decorations', () {
    testWidgets('snow overlay never takes a tap', (t) async {
      var taps = 0;
      await t.pumpWidget(MaterialApp(
        home: SnowOverlay(
          enabled: true,
          child: Scaffold(body: Center(child: TextButton(onPressed: () => taps++, child: const Text('اضغط')))),
        ),
      ));
      await t.pump(const Duration(milliseconds: 700));
      expect(find.byType(SnowField), findsOneWidget);
      await t.tap(find.text('اضغط'));
      await t.pump(const Duration(milliseconds: 50));
      expect(taps, 1);
      for (final p in [const Offset(10, 10), const Offset(200, 300)]) {
        final hits = HitTestResult();
        t.binding.hitTestInView(hits, p, t.view.viewId);
        expect(hits.path.any((e) => e.target is RenderCustomPaint && (e.target as RenderCustomPaint).painter is SnowPainter), isFalse);
      }
    });

    testWidgets('light snow (Saudi) keeps falling while a finger is down or scrolling', (t) async {
      await t.pumpWidget(const MaterialApp(home: SnowOverlay(enabled: true, light: true, child: SizedBox.expand())));
      await t.pump(const Duration(milliseconds: 700));
      double time() => (t.widget<CustomPaint>(find.byKey(const ValueKey('snowPaint'))).painter! as SnowPainter).time.value;
      final g = await t.startGesture(const Offset(200, 300));
      final before = time();
      await t.pump(const Duration(milliseconds: 300));
      await g.moveBy(const Offset(0, -120));
      await t.pump(const Duration(milliseconds: 300));
      expect(time(), greaterThan(before + .4));
      await g.up();
      final up = time();
      await t.pump(const Duration(milliseconds: 100));
      expect(time(), greaterThan(up));
    });

    testWidgets('snow pauses in the background; reduce motion → fewer flakes', (t) async {
      await t.pumpWidget(const MaterialApp(home: SnowOverlay(enabled: true, child: SizedBox.expand())));
      await t.pump(const Duration(milliseconds: 100));
      expect(t.binding.hasScheduledFrame, isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.binding.hasScheduledFrame, isFalse);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.binding.hasScheduledFrame, isTrue);
      expect(SnowPainter.flakeCount(const Size(393, 852)), inInclusiveRange(SnowField.minFlakes, SnowField.maxFlakes));
      expect(SnowPainter.flakeCount(const Size(1440, 900)), SnowField.maxFlakes);
      expect(SnowPainter.flakeCount(const Size(393, 852), reduceMotion: true), lessThan(SnowField.minFlakes));
    });

    test('snow caps: stable per element, different between elements', () {
      const size = Size(360, SnowCap.rise + SnowCap.hang);
      String bounds(String seed) {
        final p = SnowCapPainter(seed: stableSeed(seed)).buildPath(size);
        final len = p.computeMetrics().fold<double>(0, (a, m) => a + m.length);
        return '${p.getBounds()} ${len.toStringAsFixed(2)}';
      }
      expect(stableSeed('pricesCard'), stableSeed('pricesCard'));
      expect(bounds('pricesCard'), bounds('pricesCard'));
      final seeds = ['pricesCard', 'summaryCard', 'newSale', 'newPurchase'];
      expect({for (final s in seeds) stableSeed(s)}.length, seeds.length);
      final shapes = {for (final s in seeds) bounds(s)};
      expect(shapes.length, seeds.length);
    });

    testWidgets('snow cap without a seasonal theme is the child itself', (t) async {
      const child = SizedBox(key: ValueKey('c'), width: 100, height: 48);
      await t.pumpWidget(MaterialApp(theme: buildShopTheme(shop.colors), home: const Center(child: SnowCap(seed: 'x', child: child))));
      expect(find.descendant(of: find.byType(SnowCap), matching: find.byType(Stack)), findsNothing);
      await t.pumpWidget(MaterialApp(theme: buildShopTheme(shop.colors, seasonal: SeasonalTheme.winter), home: const Center(child: SnowCap(seed: 'x', child: child))));
      await t.pump(const Duration(milliseconds: 700));
      expect(capPaint, findsOneWidget);
    });
  });
}

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}
