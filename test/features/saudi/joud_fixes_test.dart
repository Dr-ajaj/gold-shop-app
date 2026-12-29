/// Owner's notes of 2026-12-29 on the Al-Joud guide (Saudi base only):
/// «مصدر الأسعار» of a Syrian shop in the lira names the metals authority and
/// offers no Telegram; segmented labels stay on one line, all at one size.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final _syrian = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل سوري', 'country': 'SY', 'base': 'saudi'});
final _saudi = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل سعودي', 'country': 'SA'});

/// The statics `main()` sets for [shop].
void _home(ShopConfig shop) {
  HomeShop.saudi = shop.saudiBase;
  HomeShop.country = shop.country;
  Terms.saudi = HomeShop.saudiByDefault;
  AppMarket.current = Terms.saudi ? Market.saudi : Market.syria;
  addTearDown(() {
    HomeShop.saudi = Terms.saudi = false;
    HomeShop.country = '';
    AppMarket.current = Market.syria;
  });
}

Future<FakeBackend> _pumpPrices(WidgetTester t, ShopConfig shop) async {
  _home(shop);
  t.view.physicalSize = const Size(500, 3000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final b = FakeBackend(signedInAs: Role.owner, seed: false);
  final prices = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw StateError('offline'));
  addTearDown(prices.dispose);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
        pricesServiceProvider.overrideWithValue(prices),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        builder: (c, w) => Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: DisplayCurrencyScope(child: w!)),
        ),
        home: const Scaffold(body: PricesPage()),
      ),
    ),
  );
  await t.pumpAndSettle();
  return b;
}

Future<void> _pumpSeg(WidgetTester t, double width) async {
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(_saudi.colors),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: SegControl<int>(small: true, options: const [(0, 'تسليم ذهب'), (1, 'استلام مشغولات'), (2, 'دفع أجور')], selected: 1, onChanged: (_) {}),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  group('«مصدر الأسعار»', () {
    testWidgets('a Syrian shop in the lira: the authority, no Telegram, no wrong link', (t) async {
      await _pumpPrices(t, _syrian);
      expect(find.byKey(const ValueKey('prSourcePma')), findsOneWidget);
      // The gold source is the authority by default, الليرة اليوم its backup.
      expect(find.byKey(const ValueKey('prGoldSource')), findsOneWidget);
      expect(find.text('احتياطي: الليرة اليوم'), findsOneWidget);
      expect(find.byKey(const ValueKey('prSource')), findsNothing);
      expect(find.textContaining('تيليغرام'), findsNothing);
      expect(find.textContaining('t.me'), findsNothing);
      expect(find.text('الذهب: الهيئة العامة لإدارة المعادن الثمينة'), findsOneWidget);
      expect(find.text('الذهب: الليرة اليوم'), findsNothing);
      expect(find.text('فتح الليرة اليوم'), findsNothing);
      expect(find.text('الصرف: الليرة اليوم'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('prHowH')));
      await t.pumpAndSettle();
      expect(find.textContaining('تيليجرام'), findsNothing);
      expect(find.textContaining('الليرة الآن'), findsNothing);
    });

    testWidgets('a Telegram choice saved earlier: still the authority and الليرة اليوم', (t) async {
      final b = await _pumpPrices(t, _syrian);
      await b.settings.save(b.settings.current.withPricesSource(PricesSourcePref.telegram));
      await t.pumpAndSettle();
      expect(find.text('الصرف: الليرة اليوم'), findsOneWidget);
      expect(find.textContaining('t.me'), findsNothing);
    });

    testWidgets('the same shop in riyals and a Saudi shop: as before, no source named', (t) async {
      final b = await _pumpPrices(t, _syrian);
      await b.settings.save(b.settings.current.withDisplayCurrency(DisplayCurrency.sar));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('prSourcePma')), findsNothing);
      expect(find.byKey(const ValueKey('prSource')), findsNothing);
      expect(find.textContaining('الهيئة العامة'), findsNothing);
      expect(find.text('سعر الصرف'), findsOneWidget);
    });

    testWidgets('a Saudi shop: no source card', (t) async {
      await _pumpPrices(t, _saudi);
      expect(find.byKey(const ValueKey('prSourcePma')), findsNothing);
      expect(find.byKey(const ValueKey('prSource')), findsNothing);
      expect(find.textContaining('الهيئة العامة'), findsNothing);
    });
  });

  group('segmented labels', () {
    List<Text> labels(WidgetTester t) => [for (final s in ['تسليم ذهب', 'استلام مشغولات', 'دفع أجور']) t.widget<Text>(find.text(s))];

    testWidgets('Saudi base, phone width: every label on one line, one size for all', (t) async {
      HomeShop.saudi = true;
      addTearDown(() => HomeShop.saudi = false);
      await _pumpSeg(t, 300);
      final ts = labels(t);
      expect(ts.map((x) => x.maxLines).toSet(), {1});
      final sizes = ts.map((x) => x.style!.fontSize).toSet();
      expect(sizes.length, 1);
      expect(sizes.single! < 16, isTrue);
      final heights = [for (final s in ['تسليم ذهب', 'استلام مشغولات', 'دفع أجور']) t.getSize(find.text(s)).height].toSet();
      expect(heights.length, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('Saudi base, wide: the labels keep their size', (t) async {
      HomeShop.saudi = true;
      addTearDown(() => HomeShop.saudi = false);
      await _pumpSeg(t, 1000);
      expect(labels(t).map((x) => x.style!.fontSize).toSet(), {16.0});
    });

    testWidgets('Dar Dahab: unchanged', (t) async {
      await _pumpSeg(t, 300);
      final ts = labels(t);
      expect(ts.map((x) => x.maxLines).toSet(), {null});
      expect(ts.map((x) => x.style!.fontSize).toSet(), {16.0});
    });
  });
}
