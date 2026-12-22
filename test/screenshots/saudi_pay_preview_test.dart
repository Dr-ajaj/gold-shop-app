/// Previews of the Saudi showcase's sale form (riyal, payment methods, remaining
/// amount), written to `$PREVIEW_DIR`; run like `preview_test.dart`.
@Tags(['screenshots'])
library;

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

const _phone = Size(390, 844);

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

  Finder input(String l) => find.descendant(of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == l), matching: find.byType(TextField)).first;

  Future<ProviderContainer> openForm(WidgetTester t, Size size) async {
    final c = await pump(t, const Scaffold(body: SalesScreen()), size, saudiShop());
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create(customerId: 'c1'));
    await _settle(t);
    await t.enterText(input('وزن القطعة بالغرام'), '10');
    await t.enterText(find.byKey(const ValueKey('saleTotal')), '4500');
    await t.enterText(find.descendant(of: find.byType(PayLineRow).first, matching: find.byType(TextField)), '3000');
    await _settle(t);
    return c;
  }

  for (final (name, method) in [('mada', PayMethod.mada), ('other', PayMethod.tamara)]) {
    testWidgets(name, (t) async {
      await openForm(t, const Size(390, 1500));
      final row = t.widget<PayLineRow>(find.byType(PayLineRow).first);
      row.onChanged(row.line.copyWith(method: method));
      await _settle(t);
      await t.ensureVisible(find.byKey(const ValueKey('saleSettle')));
      await Scrollable.ensureVisible(t.element(find.byType(PayLineRow).first), alignment: .2);
      await _settle(t);
      await save(t, 'form_$name');
    });
  }

  for (final name in ['method', 'currency']) {
    testWidgets('menu $name', (t) async {
      await openForm(t, _phone);
      await Scrollable.ensureVisible(t.element(find.byType(PayLineRow).first), alignment: .2);
      await _settle(t);
      await t.tap(find.descendant(of: find.byType(PayLineRow), matching: find.text(name == 'method' ? 'كاش' : 'ريال')));
      await save(t, 'menu_$name');
    });
  }

  testWidgets('home', (t) async {
    await pump(t, const Scaffold(body: SalesScreen()), _phone, saudiShop());
    await save(t, 'home');
  });

  testWidgets('menu settings', (t) async {
    await pump(t, const Scaffold(body: SettingsScreen()), _phone, saudiShop());
    await t.tap(find.text('التطبيق'));
    await _settle(t);
    await t.tap(find.text('العملة'));
    await save(t, 'menu_settings');
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 500));
  }
}
