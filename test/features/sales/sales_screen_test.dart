import 'package:gold_core/gold_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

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

ProviderContainer _container() => ProviderContainer(
  overrides: [
    shopConfigProvider.overrideWithValue(_shop),
    dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
  ],
);

void main() {
  test('form computes 110.5 / 4.31 / 535 → net 0.5316', () {
    final p = previewSale(
      priceText: '110.5',
      weightText: '4.31',
      feeText: '',
      payLines: const [PayLineDraft(amountText: '535')],
      rateText: '154.75',
      defaultRate: 154.75,
    );
    expect(f4(p.calc!.net), '0.5316');
    expect(p.weightReading, 'أربعة غرامات وواحد وثلاثون سانتي');
  });

  test('payments 100 USD + 928.50 SYP @154.75 → 106.00', () {
    final r = readPayments(const [
      PayLineDraft(amountText: '100'),
      PayLineDraft(method: PayMethod.shamcash, currency: Currency.syp, amountText: '928.50'),
    ], '154.75', 1);
    expect(r.ok, isTrue);
    expect(f2(r.sum), '106.00');
    expect(r.rate, 154.75);
  });

  test('SYP line without rate asks for the market rate', () {
    final r = readPayments(const [PayLineDraft(currency: Currency.syp, amountText: '900')], '', 154.75);
    expect(r.error, 'أدخل سعر السوق للّيرة');
  });

  testWidgets('month net 2.2517 with the fake seed; form shows live net', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    final c = _container();
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pump();
    expect(find.text('2.2517'), findsOneWidget);
    expect(find.text('صافي 11/2026 (غ)'), findsOneWidget);

    expect(find.text('+ بيع جديد'), findsOneWidget);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('بيع جديد'), findsOneWidget);
    final inputs = find.byType(TextField);
    // price, weight, payment amount
    await tester.enterText(inputs.at(0), '110.5');
    await tester.enterText(inputs.at(1), '4.31');
    await tester.enterText(inputs.at(2), '535');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('0.5316 غ'), findsWidgets);
    expect(c.read(scopeSalesProvider).length, 2);
  });

  test('basket split by piece value', () {
    const a = BasketPiece(karat: 21, price: 100, weight: 3, fee: 0, note: '');
    const b = BasketPiece(karat: 21, price: 100, weight: 1, fee: 0, note: '');
    final r = splitBasket([a, b], const [PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 400)], 400, 40);
    expect(r[0].received, 300);
    expect(r[1].received, 100);
    expect(r[0].payments.single.amount, 300);
    expect(r[1].owed, 10);
  });

  testWidgets('several pieces for one customer in one window', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    final c = _container();
    addTearDown(c.dispose);
    await tester.pumpWidget(_app(c));
    await tester.pump();
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    final inputs = find.byType(TextField);
    await tester.enterText(inputs.at(0), '110.5');
    await tester.enterText(inputs.at(1), '4.31');
    await tester.pump();
    final add = find.byKey(const ValueKey('saleAddPiece'));
    await tester.ensureVisible(add);
    await tester.pump();
    await tester.tap(add);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('القطعة 1'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tester.enterText(find.byType(TextField).at(2), '700');
    await tester.pump();
    final save = find.text('حفظ').last;
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 500));
    expect(c.read(lastBasketProvider).length, 2);
    final sum = c.read(lastBasketProvider).fold<double>(0, (a, s) => a + s.receivedUsd);
    expect(sum, closeTo(700, 1e-9));
    await tester.pump(const Duration(seconds: 4));
  });
}
