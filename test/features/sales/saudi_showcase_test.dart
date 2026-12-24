/// «حساب العرض» in riyal: Saudi payment methods and currencies, amounts typed
/// in the display currency, and «المتبقي على العميل» worked out by itself.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/debt_forms.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart';
import 'package:gold_shop_app/features/settings/domain/cash_logic.dart';
import 'package:material_ui/material_ui.dart';

import 'dart:convert';
import 'dart:io';

void main() {
  group('logic', () {
    const perUsd = {Currency.sar: 3.75, Currency.eur: 3.75 / 4.0};

    test('riyal, dollar and euro lines add up in USD', () {
      final r = readPayments(
        const [
          PayLineDraft(method: PayMethod.mada, currency: Currency.sar, amountText: '375'),
          PayLineDraft(amountText: '50'),
          PayLineDraft(method: PayMethod.visa, currency: Currency.eur, amountText: '75'),
        ],
        '',
        1,
        perUsd: perUsd,
      );
      expect(r.error, isNull);
      expect(r.sum, closeTo(100 + 50 + 80, 1e-9));
    });

    test('a euro line without a rate is refused', () {
      final r = readPayments(const [PayLineDraft(currency: Currency.eur, amountText: '10')], '', 1, perUsd: {Currency.eur: double.nan});
      expect(r.error, 'أدخل سعر صرف اليورو');
    });

    test('payment lines keep their rate through JSON; old lines are unchanged', () {
      const l = PaymentLine(method: PayMethod.tabby, currency: Currency.eur, amount: 10, perUsd: .9);
      final b = PaymentLine.fromJson(l.toJson());
      expect((b.method, b.currency, b.amount, b.perUsd), (PayMethod.tabby, Currency.eur, 10.0, .9));
      expect(const PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 5).toJson(), {'m': 'cash', 'cur': 'USD', 'amt': 5.0});
    });

    test('settle: remaining, change and the automatic total', () {
      expect(settle(piecesValue: 500, paid: 300).remaining, 200);
      final margin = settle(piecesValue: 500, paid: 650);
      expect((margin.total, margin.remaining, margin.change), (650, 0, 0));
      expect(settle(piecesValue: 500, paid: 650, typedTotal: 700).remaining, 50);
      expect(settle(piecesValue: 500, paid: 750, typedTotal: 700).change, 50);
      expect(settle(piecesValue: 500, paid: double.nan).remaining, 500);
      expect(settle(piecesValue: 1, paid: 1 / 3 * 3 - 1e-9, typedTotal: 1).remaining, 0);
    });

    test('cash close: one drawer per method in riyal; the real shop keeps its own', () {
      final sale = Sale(
        id: 'a', date: '2026-11-05', karat: 21, price: 100, weight: 1, receivedUsd: 100, //
        payments: const [
          PaymentLine(method: PayMethod.mada, currency: Currency.sar, amount: 400, perUsd: 3.75),
          PaymentLine(method: PayMethod.change, currency: Currency.sar, amount: 25, perUsd: 3.75),
        ],
      );
      final e = expectedByBucket([sale]);
      expect(visibleBuckets(e, saudi: true).map((b) => b.label), ['كاش (ريال)', 'مدى (ريال)']);
      expect((e['cash_sar'], e['mada_sar']), (-25, 400));
      expect(expectedByBucket(const []).keys, cashBuckets.map((b) => b.key));
      expect(visibleBuckets(expectedByBucket(const [])).map((b) => b.key), ['usd_cash', 'syp_cash']);
    });

    test('a debt paid in riyal is taken off in USD', () {
      final r = readDebtPayment(const [PayLineDraft(method: PayMethod.mada, currency: Currency.sar, amountText: '375')], '', 1, 100, perUsd: perUsd);
      expect(r.error, isNull);
      final p = DebtPayment.create(customerId: 'c', amount: r.lines.single.amount, method: PayMethod.mada, currency: Currency.sar, rate: r.lines.single.perUsd);
      expect(p.amountUsd, closeTo(100, 1e-9));
    });
  });

  group('sale form', () {
    late FakeBackend fake;
    final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

    var seeded = <String>{};

    Future<ProviderContainer> open(WidgetTester tester, {bool showcase = true}) async {
      tester.view.physicalSize = const Size(500, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fake = FakeBackend(signedInAs: Role.owner, showcase: showcase);
      seeded = fake.salesT.keys.toSet();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(DataBackend.fake(fake))],
          child: MaterialApp(
            theme: buildTheme(shop.colors),
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(
                data: const MediaQueryData(size: Size(500, 3200), disableAnimations: true),
                child: DisplayCurrencyScope(child: Scaffold(body: SalesScreen())),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final c = ProviderScope.containerOf(tester.element(find.byType(SalesScreen)));
      c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
      await tester.pumpAndSettle();
      return c;
    }

    Finder field(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);
    Finder input(String label) => find.descendant(of: field(label), matching: find.byType(TextField)).first;
    Finder inForm(Finder f) => find.descendant(of: find.byType(SaleFormCard), matching: f);
    Finder amount([int i = 0]) => find.descendant(of: find.byType(PayLineRow).at(i), matching: find.byType(TextField));
    Finder total() => find.descendant(of: find.byKey(const ValueKey('saleTotal')), matching: find.byType(TextField));
    // The sale the form just added. Not by createdAt: the fake clock takes the real
    // time of day, so before 08:00 UTC the seeded sales look newer.
    Sale newest() => fake.salesT.values.singleWhere((x) => !seeded.contains(x.id));
    Future<void> save(WidgetTester tester) async {
      await tester.tap(inForm(find.text('حفظ')));
      await tester.pumpAndSettle();
    }

    testWidgets('price is prefilled and typed in riyal, saved in USD', (tester) async {
      await open(tester);
      expect(inForm(find.text('سعر الغرام ر.س')), findsOneWidget);
      expect(inForm(find.text('405')), findsOneWidget); // 108 $ × 3.75
      expect(inForm(find.textContaining(r'$')), findsNothing);
      expect(inForm(find.textContaining('ل.س')), findsNothing);
      await tester.enterText(input('وزن القطعة بالغرام'), '10');
      await tester.enterText(amount(), '4500');
      await tester.pumpAndSettle();
      expect(inForm(find.text('450.00')), findsOneWidget); // gross profit in riyal
      await save(tester);
      final s = newest();
      expect((s.price, s.weight, s.receivedUsd, s.debtUsd), (108, 10, 1200, 0));
      expect((s.payments.single.currency, s.payments.single.amount), (Currency.sar, 4500));
    });

    testWidgets('remaining follows total − paid and needs a customer', (tester) async {
      await open(tester);
      await tester.enterText(input('وزن القطعة بالغرام'), '10');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(total()).controller!.text, '4050');
      await tester.enterText(total(), '4500');
      await tester.enterText(amount(), '3000');
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('saleSettle')), matching: find.text('1500.00 ر.س')), findsOneWidget);
      final before = fake.salesT.length;
      await save(tester);
      expect(fake.salesT.length, before);
      expect(find.textContaining('اختر العميل لتسجيل المبلغ المتبقي'), findsOneWidget);
    });

    testWidgets('paying above the typed total saves the change line', (tester) async {
      await open(tester);
      await tester.enterText(input('وزن القطعة بالغرام'), '10');
      await tester.enterText(total(), '4500');
      await tester.enterText(amount(), '5000');
      await tester.pumpAndSettle();
      expect(find.text('المبلغ المُعاد للعميل'), findsOneWidget);
      await save(tester);
      final s = newest();
      expect(s.receivedUsd, closeTo(1200, 1e-9));
      expect((s.payments.last.isChange, s.payments.last.amount), (true, 500));
    });

    testWidgets('a customer sale with a rest opens again with the same numbers', (tester) async {
      final c = await open(tester);
      c.read(saleFormProvider.notifier).close();
      await tester.pumpAndSettle();
      c.read(saleFormProvider.notifier).open(const SaleFormRequest.create(customerId: 'c1'));
      await tester.pumpAndSettle();
      await tester.enterText(input('وزن القطعة بالغرام'), '10');
      await tester.enterText(total(), '4500');
      await tester.enterText(amount(), '3000');
      await tester.pumpAndSettle();
      await save(tester);
      final s = newest();
      expect((s.receivedUsd, s.debtUsd), (800, 400));
      c.read(saleFormProvider.notifier).open(SaleFormRequest.edit(s));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(total()).controller!.text, '4500');
      await save(tester);
      expect((fake.salesT[s.id]!.receivedUsd, fake.salesT[s.id]!.debtUsd), (800, 400));
    });

    testWidgets('payment methods and currencies are the Saudi ones', (tester) async {
      await open(tester);
      await tester.tap(inForm(find.text('كاش')));
      await tester.pumpAndSettle();
      for (final m in ['مدى', 'فيزا', 'ماستركارد', 'أخرى']) {
        expect(find.text(m), findsOneWidget, reason: m);
      }
      expect(find.text('شام كاش'), findsNothing);
      await tester.tap(find.text('أخرى'));
      await tester.pumpAndSettle();
      // «أخرى» adds a second box: American Express first, Tamara and Tabby in its list
      await tester.tap(inForm(find.text('أمريكان إكسبريس')));
      await tester.pumpAndSettle();
      expect(find.text('تمارا'), findsOneWidget);
      expect(find.text('تابي'), findsOneWidget);
      await tester.tap(find.text('تمارا'));
      await tester.pumpAndSettle();
      await tester.tap(inForm(find.text('ريال')));
      await tester.pumpAndSettle();
      expect(find.text('دولار أمريكي'), findsOneWidget);
      await tester.tap(find.text('يورو أوروبي'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('saleEurRate')), findsOneWidget);
    });

    testWidgets('changing the currency closes a half-typed form', (tester) async {
      final c = await open(tester);
      fake.settingsV = fake.settingsV.withDisplayCurrency(DisplayCurrency.syp);
      fake.changed();
      await tester.pumpAndSettle();
      expect(c.read(saleFormProvider), isNull);
      c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
      await tester.pumpAndSettle();
      expect(inForm(find.text('سعر الغرام ل.س')), findsOneWidget);
      await tester.tap(inForm(find.text('كاش')));
      await tester.pumpAndSettle();
      expect(find.text('شام كاش'), findsOneWidget);
    });

    testWidgets('the real shop keeps its form, even with a riyal display', (tester) async {
      await open(tester, showcase: false);
      fake.settingsV = fake.settingsV.withDisplayCurrency(DisplayCurrency.sar);
      fake.changed();
      await tester.pumpAndSettle();
      expect(inForm(find.text(r'سعر الغرام $')), findsOneWidget);
      expect(inForm(find.text('+ الباقي للزبون')), findsOneWidget);
      expect(inForm(find.text(r'سعر السوق (ل.س جديدة / $)')), findsOneWidget);
      expect(find.byKey(const ValueKey('saleTotal')), findsNothing);
      expect(find.byKey(const ValueKey('saleSettle')), findsNothing);
    });
  });
}
