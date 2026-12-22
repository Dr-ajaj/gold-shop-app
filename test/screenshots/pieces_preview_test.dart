/// Preview screenshot of «المعروضات».
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/pieces_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/features/pieces/pieces_page.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';



Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  const plex = [
    'assets/fonts/IBMPlexSansArabic-Regular.ttf',
    'assets/fonts/IBMPlexSansArabic-Medium.ttf',
    'assets/fonts/IBMPlexSansArabic-Bold.ttf',
  ];
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': plex,
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
    for (final fam in ['Roboto', 'FlutterTest', 'Ahem', 'sans-serif', 'system-ui', '.AppleSystemUIFont', 'Segoe UI', 'Arial', 'Ubuntu', 'Cantarell', 'Noto Sans', 'Noto Sans Arabic', 'packages/cupertino_icons/CupertinoIcons']) fam: plex,
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(f(p));
    }
    try {
      await loader.load();
    } catch (_) {}
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  final shop = ShopConfig.fromJson(
    'dar_dahab',
    (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
  );
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester tester, String name) async {
    await _settle(tester);
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> pump(WidgetTester tester, Widget home, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final fake = FakeBackend(signedInAs: Role.owner, showcase: true, openTools: true);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            home: home,
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  const phone = Size(390, 844);
  Finder note() => find.descendant(of: find.byKey(const ValueKey('saleNote')), matching: find.byType(TextField));

  Future<void> openSale(WidgetTester tester) async {
    await pump(tester, const Scaffold(body: SalesScreen()), phone);
    ProviderScope.containerOf(tester.element(find.byType(SalesScreen))).read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await _settle(tester);
  }

  testWidgets('pieces page', (tester) async {
    await pump(tester, const PiecesPage(), const Size(390, 1150));
    await save(tester, 'pieces_1_page');
  });

  testWidgets('picker', (tester) async {
    await openSale(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('salePickPiece')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('salePickPiece')));
    await save(tester, 'pieces_2_picker');
  });

  testWidgets('suggestions then selected', (tester) async {
    await openSale(tester);
    await tester.enterText(note(), 'خاتم');
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('pieceSuggestions')));
    await save(tester, 'pieces_3_suggest');
    await tester.tap(find.byKey(const ValueKey('suggest_piece4')));
    await _settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('selectedPiece')));
    await save(tester, 'pieces_4_selected');
  });
}
