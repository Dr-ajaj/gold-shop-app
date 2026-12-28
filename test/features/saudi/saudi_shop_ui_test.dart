/// The screens of a real Saudi shop (not «حساب العرض»): riyals and Saudi
/// payment methods, drafts and display pieces only while the server opened
/// them, and the settings a real shop needs.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sale_drafts.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/prices_card.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل تجريبي', 'country': 'SA'});

FakeBackend _backend({Set<String> open = const {Features.displayPieces, Features.saleDrafts}}) {
  final b = FakeBackend(signedInAs: Role.owner, seed: false);
  b.features.openForDemo(open);
  // The world price only: no lira rate anywhere.
  final gold = const WorldGoldParser().parse('{"spot_usd_oz": 3110.34768}') as GoldOk;
  b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.world, gold: gold.byKarat));
  return b;
}

late LivePricesService _prices;

Future<ProviderContainer> _pump(WidgetTester t, FakeBackend b, Widget home) async {
  HomeShop.saudi = Terms.saudi = true;
  addTearDown(() => HomeShop.saudi = Terms.saudi = false);
  t.view.physicalSize = const Size(500, 4200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  _prices = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudi: true, fetch: (_) async => throw StateError('not asked'));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(_shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
        pricesServiceProvider.overrideWithValue(_prices),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ],
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
        builder: (c, w) => Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: DisplayCurrencyScope(child: w!)),
        ),
        home: Scaffold(body: home),
      ),
    ),
  );
  await t.pumpAndSettle();
  return ProviderScope.containerOf(t.element(find.byWidget(home)));
}

void main() {
  Finder inForm(Finder f) => find.descendant(of: find.byType(SaleFormCard), matching: f);
  Finder input(String label) =>
      find.descendant(of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label), matching: find.byType(TextField)).first;

  testWidgets('a sale in riyals without any lira rate', (t) async {
    final b = _backend();
    final c = await _pump(t, b, const SalesScreen());
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await t.pumpAndSettle();
    expect(inForm(find.text('سعر الجرام ر.س')), findsOneWidget);
    expect(find.textContaining('ل.س'), findsNothing);
    expect(find.textContaining('ليرة'), findsNothing);
    await t.enterText(input('وزن القطعة بالجرام'), '10');
    await t.enterText(find.descendant(of: find.byType(PayLineRow).first, matching: find.byType(TextField)), '3750');
    await t.pumpAndSettle();
    await t.tap(inForm(find.text('حفظ')));
    await t.pumpAndSettle();
    final s = b.salesT.values.single;
    // The price shown is 328.13 riyals per gram of 21; it is saved and
    // calculated in dollars as always.
    expect(s.price, closeTo(328.13 / 3.75, 1e-9));
    expect((s.weight, s.receivedUsd), (10.0, 1000.0));
    expect((s.payments.single.currency, s.payments.single.amount, s.payments.single.perUsd), (Currency.sar, 3750.0, 3.75));
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a draft is saved with the shop and opens again', (t) async {
    final b = _backend();
    final c = await _pump(t, b, const SalesScreen());
    // Hidden while there is no draft.
    expect(find.text('المسودات'), findsNothing);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await t.pumpAndSettle();
    await t.enterText(input('وزن القطعة بالجرام'), '4.31');
    await t.tap(find.byKey(const ValueKey('saleSaveDraft')));
    await t.pumpAndSettle();
    expect(b.drafts.draftsT.values.single.data['weight'], '4.31');
    expect(b.salesT, isEmpty);
    expect(c.read(saleDraftsProvider).single.weightText, '4.31');
    expect(find.text('المسودات'), findsOneWidget);
    // Added on another device: shows by itself.
    b.drafts.draftsT['x'] = DraftRow(id: 'x', savedAt: DateTime(2030), data: const {'note': 'سوار من جهاز آخر', 'weight': '2'}, createdBy: 'u9');
    b.changed();
    await t.pumpAndSettle();
    expect(find.textContaining('سوار من جهاز آخر'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('switched off on the server: no drafts, no display pieces', (t) async {
    final c = await _pump(t, _backend(open: const {}), const SalesScreen());
    expect(find.text('المسودات'), findsNothing);
    expect(c.read(piecesRepoProvider), isNull);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('saleSaveDraft')), findsNothing);
  });

  testWidgets('settings keep what a real shop needs', (t) async {
    await _pump(t, _backend(), const SettingsScreen());
    for (final g in ['tools', 'team', 'app']) {
      await t.tap(find.byKey(ValueKey('groupHeader_$g')));
      await t.pumpAndSettle();
      final rows = switch (g) { 'tools' => ['المعروضات'], 'app' => ['العملة'], _ => const <String>[] };
      for (final r in rows) {
        expect(find.byKey(ValueKey('row_$r')), findsOneWidget, reason: r);
      }
      // Removed on 2026-12-26: the shop's numbers stay hidden from the developer.
      expect(find.byKey(const ValueKey('row_الدعم الفني')), findsNothing);
    }
  });

  testWidgets('the home prices follow the chosen currency; its word is small, on the left', (t) async {
    final b = _backend();
    await b.settings.save(b.settings.current.withDisplayCurrency(DisplayCurrency.jod));
    await _pump(t, b, const SalesScreen());
    final card = find.byType(PricesCard);
    Finder inCard(Finder f) => find.descendant(of: card, matching: f);
    expect(inCard(find.textContaining('ر.س')), findsNothing);
    expect(inCard(find.text('شراء (${DisplayCurrency.jod.symbol})')), findsOneWidget);
    expect(inCard(find.text('0.709')), findsNWidgets(2));
    // 87.5 dollars a gram of 21 = 62.04 dinars.
    final number = inCard(find.text('62.04')).first, word = inCard(find.text(DisplayCurrency.jod.symbol)).first;
    expect(t.getRect(word).right <= t.getRect(number).left, isTrue);
    expect(t.widget<Text>(word).style!.fontSize! < 14, isTrue);
  });

  testWidgets('prices typed by hand are riyals and need no lira rate', (t) async {
    final b = _backend();
    await _pump(t, b, const PricesPage());
    expect(find.textContaining('ليرة'), findsNothing);
    await t.tap(find.text('تعديل يدوي'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('epub')), findsNothing);
    expect(find.textContaining('ل.س'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('ep21b')), '337.5');
    await t.enterText(find.byKey(const ValueKey('ep21s')), '345');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    final g = _prices.current.gold;
    expect((g[21]!.usdBuy, g[21]!.usdSell), (90, 92));
    expect(g[24]!.usdSell, 100);
    await t.pump(const Duration(seconds: 5));
  });
}
