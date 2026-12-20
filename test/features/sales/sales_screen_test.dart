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

  testWidgets('«حفظ وإضافة بيع جديد» saves the piece and keeps the window open', (tester) async {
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
    await tester.enterText(inputs.at(2), '535');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.ensureVisible(find.text('+ حفظ وإضافة بيع جديد'));
    await tester.pump();
    await tester.tap(find.text('+ حفظ وإضافة بيع جديد'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تم حفظ القطعة ✓ أضف القطعة التالية'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('بيع جديد'), findsOneWidget); // still open
    // weight + payment are empty for the next piece; price stays
    expect(find.text('4.31'), findsNothing);
    expect(find.text('110.5'), findsOneWidget);
  });
}
