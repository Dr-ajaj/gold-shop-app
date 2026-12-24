import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_logic.dart';
import 'package:gold_shop_app/features/pieces/pieces_page.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

ProviderContainer _container(FakeBackend f) => ProviderContainer(
  overrides: [shopConfigProvider.overrideWithValue(_shop), dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
);

Future<void> _pump(WidgetTester tester, ProviderContainer c, Widget home) async {
  tester.view.physicalSize = const Size(1200, 6000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, child) => DisplayCurrencyScope(child: child!),
        home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: home)),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _openSale(WidgetTester tester, ProviderContainer c) async {
  await _pump(tester, c, const SalesScreen());
  c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, Finder f) => tester.widget<TextField>(f).controller!.text;
Finder _in(Key k) => find.descendant(of: find.byKey(k), matching: find.byType(TextField));

void main() {
  FakeBackend demo() => FakeBackend(signedInAs: Role.owner, showcase: true, openTools: true);
  final note = _in(const ValueKey('saleNote'));
  // Form order: price, weight, payment. The showcase shows riyals (×3.75).
  Finder field(int i) => find.byType(TextField).at(i);

  test('real shops get no pieces', () {
    expect(DataBackend.fake(FakeBackend(signedInAs: Role.owner)).pieces, isNull);
    expect(DataBackend.fake(demo()).pieces, isNotNull);
  });

  test('price follows the gold price plus the making charge', () {
    const p = ShopPiece(id: 'x', number: 1, name: 'x', category: PieceCategory.rings, karat: 21, weight: 2, makingUsd: 5);
    expect(pieceTotalUsd(p, const PricesState(gold: {21: KaratPrice(usdBuy: 90, usdSell: 100)}), Side.sell), 210);
    expect(pieceTotalUsd(p, const PricesState(), Side.sell), isNull);
  });

  test('search ignores hamza and finds by kind, number and weight', () async {
    final all = await demo().pieces.watchAvailable().first;
    expect(matchPieces(all, 'اساور').map((p) => p.category).toSet(), {PieceCategory.bracelets});
    expect(matchPieces(all, 'خات').length, 2);
    expect(matchPieces(all, '١٠٠٣').single.name, 'خاتم مشغول');
    expect(matchPieces(all, 'طقم 46.8').single.name, 'طقم عروس');
    expect(matchPieces(all, 'خاتم', category: PieceCategory.sets), isEmpty);
  });

  testWidgets('without pieces the sale form is unchanged', (tester) async {
    await _openSale(tester, _container(FakeBackend(signedInAs: Role.owner)));
    expect(find.byKey(const ValueKey('salePickPiece')), findsNothing);
    expect(note, findsNothing);
  });

  testWidgets('typing suggests, picking fills editable fields, saving takes the piece off', (tester) async {
    final f = demo();
    final c = _container(f);
    await _openSale(tester, c);
    await tester.enterText(note, 'خا');
    await tester.pump();
    expect(find.byKey(const ValueKey('pieceSuggestions')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('suggest_piece4')));
    await tester.pump();
    expect(_text(tester, note), 'خاتم ناعم');
    expect(_text(tester, field(0)), '393.75');
    expect(_text(tester, field(1)), '2.85');
    expect(_text(tester, field(2)), '1218.38'); // 2.85 × (105 + 9) \$ in riyals
    expect(find.byKey(const ValueKey('selectedPiece')), findsOneWidget);

    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    final sale = f.salesT.values.singleWhere((s) => s.note == 'خاتم ناعم' && s.weight == 2.85);
    expect(sale.receivedUsd, closeTo(324.9, .01));
    expect(sale.debtUsd, 0);
    expect(sale.karat, 21);
    bool shown() => f.pieces.available.any((p) => p.id == 'piece4');
    expect(shown(), isFalse);
    await f.sales.update(sale.copyWith(returnedAt: () => DateTime(2026)));
    expect(shown(), isTrue);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('+ picks two pieces into one basket with the summed payment', (tester) async {
    final f = demo();
    await _openSale(tester, _container(f));
    Future<void> pick(String id) async {
      await tester.tap(find.byKey(const ValueKey('salePickPiece')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('piece_$id')));
      await tester.pumpAndSettle();
    }

    await pick('piece4');
    await tester.tap(find.byKey(const ValueKey('saleAddPiece')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('salePickPiece')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('piece_piece4')), findsNothing, reason: 'already in the basket');
    await tester.tap(find.byKey(const ValueKey('piece_piece5')));
    await tester.pumpAndSettle();
    expect(_text(tester, field(2)), '2925'); // 324.9 + 4.10 × (105 + 6) = 780 \$
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    final sold = f.salesT.values.where((s) => s.note == 'خاتم ناعم' || s.note == 'محبس سادة').where((s) => s.weight == 2.85 || s.weight == 4.1);
    expect(sold.fold<double>(0, (a, s) => a + s.receivedUsd), closeTo(780, .01));
    expect(sold.fold<double>(0, (a, s) => a + s.debtUsd), 0);
    final left = f.pieces.available.map((p) => p.id);
    expect(left, isNot(contains('piece4')));
    expect(left, isNot(contains('piece5')));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('typed payment is never replaced', (tester) async {
    await _openSale(tester, _container(demo()));
    await tester.enterText(field(2), '50');
    await tester.enterText(note, 'سبيكة');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('suggest_piece13')));
    await tester.pump();
    expect(_text(tester, field(2)), '50');
  });

  group('limits of the shop version (v162)', () {
    // 13 sample pieces: 9 kinds, 13 designs.
    FakeBackend limited(Map<String, int> l) => demo()..features.openForDemo({Features.displayPieces}, limits: {Features.displayPieces: l});
    ShopPiece piece(String id, String name, PieceCategory k) => ShopPiece(id: id, number: 0, name: name, category: k, karat: 21, weight: 3);
    Matcher refused(String what) => throwsA(isA<DataException>().having((e) => e.code, 'code', 'feature_limit').having((e) => e.messageAr, 'message', contains(what)));

    test('pieces: full until one is sold; edits always pass', () async {
      final f = limited({'pieces': 13});
      expect(f.pieces.addBlocked, contains('(13)'));
      await expectLater(f.pieces.save(piece('n', 'خاتم ناعم', PieceCategory.rings)), refused('للقطع'));
      await f.pieces.save(f.pieces.piecesT['piece1']!.copyWith(weight: 99));
      await f.sales.add(const Sale(id: 's', date: '2026-12-24', karat: 21, price: 80, weight: 3, receivedUsd: 300));
      await f.pieces.markSold('piece1', 's');
      expect(f.pieces.addBlocked, isNull);
      await f.pieces.save(piece('n', 'خاتم ناعم', PieceCategory.rings));
      expect(f.pieces.addBlocked, isNotNull);
    });

    test('categories and designs: a used one still takes pieces', () async {
      var f = limited({'categories': 8});
      await f.pieces.delete('piece13'); // the only bar: 8 kinds left
      await f.pieces.save(piece('a', 'x', PieceCategory.rings));
      await expectLater(f.pieces.save(piece('b', 'x', PieceCategory.bars)), refused('للتصنيفات'));
      await expectLater(f.pieces.save(f.pieces.piecesT['a']!.copyWith(category: PieceCategory.bars)), refused('للتصنيفات'));

      f = limited({'designs': 13});
      await f.pieces.save(piece('a', '  خاتم   ناعم ', PieceCategory.rings));
      await expectLater(f.pieces.save(piece('b', 'خاتم جديد', PieceCategory.rings)), refused('للأشكال'));
      // Lowered below what is there: nothing is lost, the rest can be edited.
      f.features.openForDemo({Features.displayPieces}, limits: {Features.displayPieces: {'pieces': 1, 'categories': 1, 'designs': 1}});
      await f.pieces.save(f.pieces.piecesT['piece12']!.copyWith(weight: 50));
      expect(f.pieces.available.length, 14);
    });
  });

  testWidgets('a full display says so instead of opening the form', (tester) async {
    final f = demo()..features.openForDemo({Features.displayPieces}, limits: {Features.displayPieces: {'pieces': 13}});
    await _pump(tester, _container(f), const PiecesPage());
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pieceAdd')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pieceName')), findsNothing);
    expect(find.textContaining('للقطع المعروضة في نسختك (13)'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('pieces page adds, filters and edits', (tester) async {
    final f = demo();
    await _pump(tester, _container(f), const PiecesPage());
    await tester.pump(); // the open features, then the pieces
    expect(find.text('عدد القطع: 13 · مجموع الوزن: 128.70 جم'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pieceAdd')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pump();
    expect(find.text('أدخل اسم القطعة'), findsOneWidget);
    await tester.enterText(_in(const ValueKey('pieceName')), 'خاتم تجربة');
    await tester.enterText(_in(const ValueKey('pieceWeight')), '3');
    await tester.enterText(_in(const ValueKey('pieceMaking')), '7');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();
    final p = f.pieces.piecesT.values.singleWhere((p) => p.name == 'خاتم تجربة');
    expect((p.number, p.karat, p.weight), (1014, 22, 3));
    expect(p.makingUsd, closeTo(7 / 3.75, 1e-9)); // typed in riyals
    await tester.tap(find.widgetWithText(TextButton, 'أطقم'));
    await tester.pumpAndSettle();
    expect(find.text('طقم عروس'), findsOneWidget);
    expect(find.text('خاتم تجربة'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });
}
