/// Previews of each branch's books in the showcase account, written to `$PREVIEW_DIR`.
@Tags(['screenshots'])
library;

import 'package:gold_shop_app/features/branches/owner_panel.dart';
import 'package:gold_shop_app/features/settings/pages/cash_close_page.dart';
import 'package:gold_shop_app/features/settings/pages/expenses_page.dart';
import 'package:gold_shop_app/features/workshop/workshop_screen.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';


Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path; // …/flutter
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ],
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    // The ★ of «وضع الخصوصية» (AppFonts.symbols; phones use their system
    // symbol font).
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'],
    // Text without a family uses the platform font on devices (Roboto /
    // system Arabic); the test default (FlutterTest) has no glyphs, so stand
    // in with the bundled Arabic font.
    for (final family in ['Roboto', 'FlutterTest'])
      family: [
        'assets/fonts/IBMPlexSansArabic-Regular.ttf',
        'assets/fonts/IBMPlexSansArabic-Medium.ttf',
        'assets/fonts/IBMPlexSansArabic-Bold.ttf',
      ],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(f(p));
    }
    try {
      await loader.load();
    } catch (_) {
      // Still produce images without the font.
    }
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
    Terms.saudi = true;
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<ProviderContainer> pump(WidgetTester tester, Widget home, Size size, FakeBackend fake) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(DataBackend.fake(fake))],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: w!)),
            home: MediaQuery(data: MediaQueryData(size: size, disableAnimations: true), child: home),
          ),
        ),
      ),
    );
    await _settle(tester);
    return ProviderScope.containerOf(tester.element(find.byWidget(home)));
  }


  Future<void> save(WidgetTester tester, String name) async {
    await _settle(tester);
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  FakeBackend demo(String? view) {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true, openTools: true), b = f.branches!, day = f.clock.today();
    f.purchasesT.removeWhere((_, p) => p.date == day);
    f.scrapT.removeWhere((_, x) => x.date == day);
    for (final (id, branch, key, v) in [('k1', BranchStore.olaya, 'mastercard_sar', 2437.5), ('k2', BranchStore.malaz, 'visa_sar', 2417.5)]) {
      f.closesT[id] = CashClose(id: id, date: day, expected: const {}, counted: {'cash_sar': 0, key: v}, createdAt: f.clock.now());
      b.assign(id, branch);
    }
    b.show(view);
    return f;
  }

  for (final (name, page, size, view) in <(String, Widget, Size, String?)>[
    ('cash_all', const CashClosePage(), const Size(390, 844), null),
    ('cash_one', const CashClosePage(), const Size(390, 844), BranchStore.olaya),
    ('expenses_all', const ExpensesPage(), const Size(390, 1250), null),
    ('workshop_all', const Scaffold(body: WorkshopScreen()), const Size(390, 844), null),
    ('reports_one', const Scaffold(body: ReportsScreen()), const Size(390, 844), BranchStore.malaz),
    ('owner_all', const OwnerPanelPage(), const Size(390, 1450), null),
    ('home_all', const Scaffold(body: SalesScreen()), const Size(390, 844), null),
    ('cash_all_ipad', const CashClosePage(), const Size(1100, 820), null),
    ('reports_land', const Scaffold(body: ReportsScreen()), const Size(844, 390), null),
    ('workshop_land', const Scaffold(body: WorkshopScreen()), const Size(844, 390), null),
  ]) {
    testWidgets(name, (t) async {
      await pump(t, page, size, demo(view));
      await save(t, name);
    });
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 500));
  }
}
