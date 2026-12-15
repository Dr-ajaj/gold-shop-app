import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show SegControl;
import 'package:gold_shop_app/features/tools/price_alert_strip.dart';
import 'package:material_ui/material_ui.dart';

/// «الكسر» inside the purchase form and «تنبيه حركة السعر» (tools preview seed:
/// scrap k1 = 21 at 4 $/g on 2026-11-04, k2 = 18 at 5 % on 2026-11-05).
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

(ProviderContainer, FakeBackend) _container({bool tools = true}) {
  final b = FakeBackend(signedInAs: Role.owner, openTools: tools);
  final c = ProviderContainer(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
    ],
  );
  c.listen(allPurchasesProvider, (_, _) {});
  c.listen(allScrapProvider, (_, _) {});
  c.listen(openFeaturesProvider, (_, _) {});
  return (c, b);
}

Widget _app(ProviderContainer c) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    theme: buildTheme(_shop.colors),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SalesScreen())),
  ),
);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _home(WidgetTester t, ProviderContainer c) async {
  t.view.physicalSize = const Size(500, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app(c));
  await _settle(t);
}

void main() {
  testWidgets('الكسر: the form swaps in, remembers the discount, saves apart from purchases', (t) async {
    final (c, b) = _container();
    addTearDown(c.dispose);
    await _home(t, c);
    c.read(mainSegmentProvider.notifier).set(MainSegment.buy);
    await _settle(t);
    // Seeded scrap shows in the list with its badge.
    expect(find.byKey(const ValueKey('scrap-k1')), findsOneWidget);
    expect(find.byKey(const ValueKey('scrap-k2')), findsOneWidget);
    final purchasesBefore = c.read(allPurchasesProvider).value!.length;

    c.read(selKaratProvider.notifier).set(21);
    c.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
    await _settle(t);
    await t.tap(find.descendant(of: find.byType(SegControl<bool>), matching: find.text('كسر')));
    await _settle(t);
    expect(find.text('خصم الكسر \$ للغرام (عيار 21)'), findsOneWidget);
    final disc = t.widget<EditableText>(find.descendant(of: find.byKey(const ValueKey('scrapDiscount')), matching: find.byType(EditableText)));
    expect(disc.controller.text, '4');

    await t.enterText(find.bySemanticsLabel('سعر غرام الذهب بالدولار'), '110');
    await t.enterText(find.bySemanticsLabel('الوزن المشترى بالغرام'), '2');
    await _settle(t);
    expect(find.text('إجمالي الكسر \$ (سعر الكسر × الوزن)'), findsOneWidget);
    await t.tap(find.text('حفظ'));
    await _settle(t);

    final added = b.scrapT.values.where((s) => s.id != 'k1' && s.id != 'k2').toList();
    expect(added, hasLength(1));
    expect(added.single.price, 106);
    expect(added.single.total, 212);
    expect(c.read(allPurchasesProvider).value!.length, purchasesBefore);
  });

  testWidgets('الكسر closed: no scrap in the list', (t) async {
    final (c, _) = _container(tools: false);
    addTearDown(c.dispose);
    await _home(t, c);
    c.read(mainSegmentProvider.notifier).set(MainSegment.buy);
    await _settle(t);
    expect(find.text('كسر'), findsNothing);
  });

  testWidgets('price alert strip: shows a crossed limit, hidden when closed', (t) async {
    final (c, b) = _container();
    addTearDown(c.dispose);
    b.settingsV = b.settingsV.withPriceAlerts({21: const PriceAlert(above: 1)});
    await _home(t, c);
    expect(find.byKey(const ValueKey('priceAlertStrip')), findsOneWidget);
    expect(find.textContaining('فوق حدّك'), findsOneWidget);
  });

  testWidgets('price alert strip: nothing crossed → hidden', (t) async {
    final (c, b) = _container();
    addTearDown(c.dispose);
    b.settingsV = b.settingsV.withPriceAlerts({21: const PriceAlert(above: 100000)});
    await _home(t, c);
    expect(find.byKey(const ValueKey('priceAlertStrip')), findsNothing);
    expect(c.read(priceAlertHitsProvider), isEmpty);
  });

  for (final open in [true, false]) {
    testWidgets('prices settings: alert section only while the tool is open ($open)', (t) async {
      final (c, b) = _container(tools: open);
      addTearDown(c.dispose);
      t.view.physicalSize = const Size(500, 6000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: buildTheme(_shop.colors),
            home: const Directionality(textDirection: TextDirection.rtl, child: PricesPage()),
          ),
        ),
      );
      await _settle(t);
      expect(find.text('تنبيه حركة السعر'), open ? findsOneWidget : findsNothing);
      if (!open) return;
      await t.enterText(find.byKey(const ValueKey('pa21u')), '120');
      await t.enterText(find.byKey(const ValueKey('pa21d')), '');
      await t.tap(find.byKey(const ValueKey('paSave')));
      await _settle(t);
      expect(b.settingsV.priceAlerts[21]?.above, 120);
      expect(b.settingsV.priceAlerts[21]?.below, isNull);
    });
  }
}
