import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/features/sales/sale_drafts.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});
const _draftBtn = ValueKey('saleSaveDraft');

Future<ProviderContainer> _pump(WidgetTester tester, DataBackend backend, {Size size = const Size(1200, 5000)}) async {
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [shopConfigProvider.overrideWithValue(_shop), dataBackendProvider.overrideWithValue(backend)],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SalesScreen())),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return c;
}

DataBackend _showcase() {
  Showcase.start();
  addTearDown(Showcase.stop);
  return Showcase.active.value!;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.pump(const Duration(milliseconds: 600)); // scroll to the focused field ends
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(seconds: 5)); // a toast may cover the next button
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('real shops have no drafts at all', (tester) async {
    final c = await _pump(tester, DataBackend.fake(FakeBackend(signedInAs: Role.owner)));
    expect(find.text('المسودات'), findsNothing);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('بيع جديد'), findsOneWidget);
    expect(find.byKey(_draftBtn), findsNothing);
  });

  testWidgets('save as draft, edit it, turn it into an invoice', (tester) async {
    final c = await _pump(tester, _showcase());
    final before = (await tester.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.length;
    // No drafts yet: no card at all.
    expect(find.text('المسودات'), findsNothing);

    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    // Nothing typed: refused.
    await _tap(tester, find.byKey(_draftBtn));
    expect(c.read(saleDraftsProvider), isEmpty);

    await tester.enterText(find.byType(TextField).at(1), '4.31');
    await _tap(tester, find.byKey(_draftBtn));
    var d = c.read(saleDraftsProvider).single;
    expect(d.weightText, '4.31');
    expect(find.text('المسودات'), findsOneWidget);
    expect(d.priceAuto, isTrue);
    expect(c.read(saleFormProvider), isNull);
    // Not a sale: nothing reached the shop's data.
    expect((await tester.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.length, before);

    // Edit: same draft, new weight; no invoice button there.
    await _tap(tester, find.text('تعديل').first);
    expect(find.text('تعديل المسودة'), findsOneWidget);
    expect(find.text('إصدار الفاتورة'), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), '5');
    await _tap(tester, find.byKey(_draftBtn));
    expect(c.read(saleDraftsProvider).single.id, d.id);
    d = c.read(saleDraftsProvider).single;
    expect(d.weightText, '5');

    // Convert without a payment: refused, the draft stays.
    await _tap(tester, find.text('تحويل إلى فاتورة'));
    await _tap(tester, find.text('إصدار الفاتورة'));
    expect(find.text('أدخل المبلغ المستلم'), findsOneWidget);
    expect(c.read(saleDraftsProvider), hasLength(1));

    await tester.enterText(find.byType(TextField).at(2), '700');
    await _tap(tester, find.text('إصدار الفاتورة'));
    expect(c.read(saleDraftsProvider), isEmpty);
    final sales = (await tester.runAsync(() => c.read(salesRepoProvider).watchSales().first))!;
    expect(sales.length, before + 1);
    final s = sales.singleWhere((x) => x.id == c.read(openSaleCardProvider));
    expect(s.weight, 5);
    expect(s.receivedUsd, 700);
    // The last draft became an invoice: the card is gone again.
    expect(find.text('المسودات'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a draft keeps the basket and every piece becomes a sale', (tester) async {
    final c = await _pump(tester, _showcase());
    final before = (await tester.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.length;
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField).at(1), '3');
    await _tap(tester, find.byKey(const ValueKey('saleAddPiece')));
    await tester.enterText(find.byType(TextField).at(1), '2');
    await tester.enterText(find.byType(TextField).at(2), '900');
    await _tap(tester, find.byKey(_draftBtn));
    final d = c.read(saleDraftsProvider).single;
    expect(d.pieceCount, 2);
    expect(d.totalWeight, 5);
    await _tap(tester, find.text('تحويل إلى فاتورة'));
    await _tap(tester, find.text('إصدار الفاتورة'));
    expect(c.read(saleDraftsProvider), isEmpty);
    expect((await tester.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.length, before + 2);
    expect(c.read(lastBasketProvider), hasLength(2));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a hand-typed price survives; an automatic one follows today', (tester) async {
    final c = await _pump(tester, _showcase());
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(find.byType(TextField).at(0), '99.5');
    await tester.enterText(find.byType(TextField).at(1), '4');
    await _tap(tester, find.byKey(_draftBtn));
    await _tap(tester, find.text('تحويل إلى فاتورة'));
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text, '99.5');
    c.read(saleFormProvider.notifier).close();
    await tester.pump();

    final d = c.read(saleDraftsProvider).single;
    final old = SaleDraft(
      id: 'old', savedAt: d.savedAt, date: '2020-01-01', dateAuto: true, karat: d.karat, priceText: '1', priceAuto: true,
      weightText: '4', rateText: d.rateText, feeText: '', feeUsd: false, note: '', owedText: '', customerId: null,
      lines: d.lines, pieces: const [],
    );
    c.read(saleFormProvider.notifier).open(SaleFormRequest.draft(old, issue: true));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller!.text, isNot('1'));
    expect(find.text('2020-01-01'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  Future<void> open(WidgetTester tester, ProviderContainer c, SaleFormRequest r) async {
    c.read(saleFormProvider.notifier).open(r);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  for (final (name, size) in [('phone', const Size(990, 5000)), ('desktop', const Size(1400, 1800))]) {
    testWidgets('$name: closing without saving keeps a draft', (tester) async {
      final c = await _pump(tester, _showcase(), size: size);
      Future<void> close() async {
        c.read(saleFormProvider.notifier).close();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      // Opened and closed untouched (even for a preselected customer): nothing.
      await open(tester, c, const SaleFormRequest.create());
      await close();
      await open(tester, c, const SaleFormRequest.create(customerId: 'c1'));
      await close();
      expect(c.read(saleDraftsProvider), isEmpty);

      await open(tester, c, const SaleFormRequest.create());
      await tester.enterText(find.byType(TextField).at(1), '4.31');
      await _tap(tester, find.byKey(const ValueKey('closeX')));
      var d = c.read(saleDraftsProvider).single;
      expect(d.weightText, '4.31');

      // Editing the draft and pressing «إلغاء» updates it, no second copy.
      await open(tester, c, SaleFormRequest.draft(d));
      await tester.enterText(find.byType(TextField).at(1), '6');
      await _tap(tester, find.text('إلغاء'));
      expect(c.read(saleDraftsProvider).single.weightText, '6');

      // Another request replaces the open form: what was typed is kept.
      await open(tester, c, const SaleFormRequest.create());
      await tester.enterText(find.byType(TextField).at(1), '2');
      d = c.read(saleDraftsProvider).single;
      await open(tester, c, SaleFormRequest.draft(d));
      expect(c.read(saleDraftsProvider).map((x) => x.weightText), containsAll(['2', '6']));
      expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text, '6');
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('a saved sale leaves no draft; real shops never keep one', (tester) async {
    for (final backend in [_showcase(), DataBackend.fake(FakeBackend(signedInAs: Role.owner))]) {
      final c = await _pump(tester, backend);
      await open(tester, c, const SaleFormRequest.create());
      await tester.enterText(find.byType(TextField).at(1), '3');
      if (backend.demo && c.read(draftsEnabledProvider)) {
        await tester.enterText(find.byType(TextField).at(2), '500');
        await _tap(tester, find.text('حفظ'));
        expect(c.read(saleFormProvider), isNull);
      } else {
        c.read(saleFormProvider.notifier).close();
        await tester.pump();
      }
      expect(c.read(saleDraftsProvider), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    }
  });

  testWidgets('in riyals a draft keeps price, total and payment as typed', (tester) async {
    LocalCur.showcase = true;
    DispCur.cur = DisplayCurrency.sar;
    DispCur.rate = 3.75;
    addTearDown(() {
      LocalCur.showcase = false;
      DispCur.cur = DisplayCurrency.usd;
      DispCur.rate = 1;
    });
    final c = await _pump(tester, _showcase());
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    String text(int i) => tester.widget<TextField>(find.byType(TextField).at(i)).controller!.text;
    final total = find.descendant(of: find.byKey(const ValueKey('saleTotal')), matching: find.byType(TextField));
    await tester.enterText(find.byType(TextField).at(0), '400');
    await tester.enterText(find.byType(TextField).at(1), '4');
    await tester.enterText(find.byType(TextField).at(2), '1000');
    await tester.enterText(total, '1700');
    await _tap(tester, find.byKey(_draftBtn));
    final d = c.read(saleDraftsProvider).single;
    expect(d.unit, 3.75);
    expect(d.goldValue, closeTo(400 * 4 / 3.75, .001));
    await _tap(tester, find.text('تحويل إلى فاتورة'));
    expect(text(0), '400');
    expect(text(2), '1000');
    expect(tester.widget<TextField>(total).controller!.text, '1700');
    c.read(saleFormProvider.notifier).close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('real shop, phone: «تعديل» while «بيع جديد» is open fills that sale', (tester) async {
    final c = await _pump(tester, DataBackend.fake(FakeBackend(signedInAs: Role.owner)), size: const Size(990, 5000));
    String weight() => tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text;
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byType(TextField).at(1), '99');
    final s = (await tester.runAsync(() => c.read(salesRepoProvider).watchSales().first))!.first;
    c.read(saleFormProvider.notifier).open(SaleFormRequest.edit(s));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(double.parse(weight()), s.weight);
    c.read(saleFormProvider.notifier).close();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('real shop, phone: «تعديل» while a new purchase is open fills that purchase', (tester) async {
    final c = await _pump(tester, DataBackend.fake(FakeBackend(signedInAs: Role.owner)), size: const Size(990, 5000));
    c.read(mainSegmentProvider.notifier).set(MainSegment.buy);
    await tester.pump(const Duration(milliseconds: 600));
    c.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
    await tester.pump(const Duration(milliseconds: 600));
    await tester.enterText(find.byType(TextField).at(1), '99');
    final p = (await tester.runAsync(() => c.read(purchasesRepoProvider).watchPurchases().first))!.first;
    c.read(purchaseFormProvider.notifier).open(PurchaseFormRequest(p));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(double.parse(tester.widget<TextField>(find.byType(TextField).at(1)).controller!.text), p.weight);
    c.read(purchaseFormProvider.notifier).close();
    await tester.pump(const Duration(seconds: 5));
  });
}
