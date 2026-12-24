import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/code_camera.dart';
import 'package:gold_shop_app/features/pieces/piece_scan.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

/// A camera that "sees" [code] when tapped.
CodeCameraBuilder _camera(String code) => (on) => GestureDetector(key: const ValueKey('camera'), onTap: () => on(code), child: const ColoredBox(color: Colors.black));

Future<FakeBackend> _openSale(WidgetTester t, {Role role = Role.owner, String? camera, bool open = true, double width = 1200}) async {
  t.view.physicalSize = Size(width, 6000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final f = FakeBackend(signedInAs: role, showcase: true);
  if (open) f.features.openForDemo({Features.displayPieces, Features.pieceBarcode});
  if (!open) f.features.openForDemo({Features.displayPieces});
  f.pieces.piecesT['piece3'] = f.pieces.piecesT['piece3']!.copyWith(barcode: () => 'SUP-77');
  for (final id in ['piece4', 'piece5']) {
    f.pieces.piecesT[id] = f.pieces.piecesT[id]!.copyWith(barcode: () => 'MODEL9');
  }
  final c = ProviderContainer(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
      codeCameraProvider.overrideWithValue(camera == null ? null : _camera(camera)),
    ],
  );
  addTearDown(c.dispose);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, child) => DisplayCurrencyScope(child: child!),
        home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SalesScreen())),
      ),
    ),
  );
  await t.pump();
  c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
  await t.pumpAndSettle();
  return f;
}

String _text(WidgetTester t, String key) => t.widget<TextField>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField))).controller!.text;
Finder _in(String key) => find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(TextField));

/// Keys as a reader sends them, each [gap] ms after the last.
Future<void> _reader(WidgetTester t, String code, {int gap = 5}) async {
  const digits = [PhysicalKeyboardKey.digit0, PhysicalKeyboardKey.digit1, PhysicalKeyboardKey.digit2, PhysicalKeyboardKey.digit3, PhysicalKeyboardKey.digit4];
  const logical = [LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4];
  for (final ch in code.split('')) {
    await t.sendKeyEvent(logical[int.parse(ch)], physicalKey: digits[int.parse(ch)]);
    await t.pump(Duration(milliseconds: gap));
  }
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await t.pumpAndSettle();
}

void main() {
  Future<void> scan(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('saleReadCode')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('camera')));
    await t.pumpAndSettle();
  }

  testWidgets('camera: the tag fills the sale', (t) async {
    await _openSale(t, camera: 'sup-77');
    await scan(t);
    expect(find.byKey(const ValueKey('selectedPiece')), findsOneWidget);
    expect(_text(t, 'saleNote'), 'خاتم مشغول');
    expect(find.text('3.2'), findsOneWidget);
  });

  testWidgets('one model on two pieces asks which', (t) async {
    await _openSale(t, camera: 'MODEL9');
    await scan(t);
    expect(find.text('اختر القطعة'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('piece_piece5')));
    await t.pumpAndSettle();
    expect(_text(t, 'saleNote'), 'محبس سادة');
  });

  testWidgets('unknown tag: added once, then known', (t) async {
    final f = await _openSale(t, camera: 'Weight: 7.5 g; Karat: 18; Item: Ring A');
    await scan(t);
    expect(_text(t, 'pieceCode'), 'Weight: 7.5 g; Karat: 18; Item: Ring A');
    expect((_text(t, 'pieceName'), _text(t, 'pieceWeight')), ('Ring A', '7.5'));
    await t.tap(find.text('حفظ').last);
    await t.pumpAndSettle();
    expect(_text(t, 'saleNote'), 'Ring A');
    final p = f.pieces.piecesT.values.firstWhere((p) => p.name == 'Ring A');
    expect((p.barcode, p.karat, p.weight), ('Weight: 7.5 g; Karat: 18; Item: Ring A', 18, 7.5));
  });

  testWidgets('staff: unknown number changes nothing, a tag with details fills', (t) async {
    await _openSale(t, role: Role.sales, camera: '6281234001240');
    await scan(t);
    expect(find.text('لا توجد قطعة بهذا الباركود'), findsOneWidget);
    expect(_text(t, 'saleNote'), '');
    await t.pump(const Duration(seconds: 5));
  });
  testWidgets('staff: a tag with details fills', (t) async {
    await _openSale(t, role: Role.sales, camera: 'الاسم: خاتم | الوزن: 4.25 جم | العيار: 21');
    await scan(t);
    expect(_text(t, 'saleNote'), 'خاتم');
    expect(find.text('4.25'), findsOneWidget);
    expect(find.byKey(const ValueKey('selectedPiece')), findsNothing);
  });

  testWidgets('a sold piece is said to be gone', (t) async {
    final f = await _openSale(t, role: Role.sales, camera: 'SUP-77');
    final sale = f.salesT.values.firstWhere((s) => s.counts);
    f.pieces.piecesT['piece3'] = f.pieces.piecesT['piece3']!.copyWith(saleId: () => sale.id);
    f.changed();
    await t.pumpAndSettle();
    await scan(t);
    expect(find.text('هذه القطعة مباعة أو غير متوفرة'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('USB reader: straight into the open sale, and through the sheet', (t) async {
    await _openSale(t);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    await _reader(t, '1003');
    expect(_text(t, 'saleNote'), 'خاتم مشغول');
    await t.tap(find.byKey(const ValueKey('saleReadCode')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('camera')), findsNothing);
    await _reader(t, '1001');
    expect(find.byKey(const ValueKey('codeText')), findsNothing);
    expect(_text(t, 'saleNote'), 'سوار مبروم');
  });

  testWidgets('typing the number in the sheet', (t) async {
    await _openSale(t);
    await t.tap(find.byKey(const ValueKey('saleReadCode')));
    await t.pumpAndSettle();
    await t.enterText(_in('codeText'), '١٠٠١');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('codeSearch')));
    await t.pumpAndSettle();
    expect(_text(t, 'saleNote'), 'سوار مبروم');
  });

  testWidgets('shop full: an unknown tag opens no form', (t) async {
    final f = await _openSale(t, camera: '6281234001240');
    f.features.openForDemo({Features.displayPieces, Features.pieceBarcode}, limits: {Features.displayPieces: {'pieces': 13}});
    await scan(t);
    expect(find.byKey(const ValueKey('pieceCode')), findsNothing);
    expect(find.text(f.pieces.addBlocked!), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('switch closed: no button, the reader does nothing', (t) async {
    await _openSale(t, open: false);
    expect(find.byKey(const ValueKey('salePickPiece')), findsOneWidget);
    expect(find.byKey(const ValueKey('saleReadCode')), findsNothing);
    FocusManager.instance.primaryFocus?.unfocus();
    await _reader(t, '1001');
    expect(_text(t, 'saleNote'), '');
  });

  test('keys by place, whatever the layout', () {
    expect([for (final k in [PhysicalKeyboardKey.keyA, PhysicalKeyboardKey.digit1, PhysicalKeyboardKey.digit0, PhysicalKeyboardKey.numpad0, PhysicalKeyboardKey.minus]) keyChar(k, shift: false)].join(), 'a100-');
    expect(keyChar(PhysicalKeyboardKey.keyZ, shift: true), 'Z');
    expect(keyChar(PhysicalKeyboardKey.semicolon, shift: true), ':');
    expect(keyChar(PhysicalKeyboardKey.shiftLeft, shift: true), '');
  });
}
