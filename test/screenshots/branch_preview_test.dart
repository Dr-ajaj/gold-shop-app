/// Previews of «الأفرع» in the showcase account, written to `$PREVIEW_DIR`.
@Tags(['screenshots'])
library;

import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/branches/transfer_page.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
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
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart';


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

  FakeBackend saudiShop() => FakeBackend(signedInAs: Role.owner, showcase: true, openTools: true);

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

  for (final (name, page, role) in <(String, Widget, Role)>[
    ('1_home', const Scaffold(body: SalesScreen()), Role.owner),
    ('2_customers', const Scaffold(body: CustomersScreen()), Role.owner),
    ('3_stock', const StockPage(), Role.owner),
    ('4_send', const TransferPage(), Role.owner),
    ('5_staff', const EmployeesPage(), Role.owner),
    ('6_settings', const Scaffold(body: SettingsScreen()), Role.owner),
  ]) {
    testWidgets(name, (t) async {
      await pump(t, page, const Size(390, 844), FakeBackend(signedInAs: role, showcase: true, openTools: true));
      if (name == '4_send') await t.tap(find.byType(CheckboxListTile).first);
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
