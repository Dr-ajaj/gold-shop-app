/// Preview screenshot of «طريقة الدفع» للمشتريات والمصاريف، وإغلاق الصندوق.
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/cash_drawer_preview_test.dart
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
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/purchases/purchases_view.dart';
import 'package:gold_shop_app/features/settings/pages/cash_close_page.dart';
import 'package:gold_shop_app/features/settings/pages/expenses_page.dart';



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
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  const day = '2026-12-25';
  Future<FakeBackend> pump(WidgetTester tester, Widget home, Size size) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final fake = FakeBackend(signedInAs: Role.owner, clock: FixedDayClock(DateTime(2026, 12, 25)));
    fake.salesT.clear();
    fake.debtPaymentsT.clear();
    fake.purchasesT.clear();
    fake.expensesT.clear();
    await fake.sales.add(Sale.create(date: day, karat: 21, price: 90, weight: 10, payments: const [
      PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 1000),
      PaymentLine(method: PayMethod.cash, currency: Currency.syp, amount: 11500),
    ], rate: 115));
    await fake.purchases.add(Purchase.create(date: day, karat: 18, price: 60, weight: 5));
    await fake.expenses.add(Expense.create(date: day, category: 'كهرباء', amountUsd: 50));
    await fake.expenses.add(Expense.create(date: day, category: 'أخرى', amountUsd: 20, paidBy: const PaidBy(PayMethod.cash, Currency.syp, 115)));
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
            builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            home: home,
          ),
        ),
      ),
    );
    await _settle(tester);
    return fake;
  }

  testWidgets('cash close', (tester) async {
    await pump(tester, const CashClosePage(), const Size(390, 640));
    await tester.enterText(find.byKey(const ValueKey('count_usd_cash')), '650');
    await save(tester, 'drawer_1_close');
  });

  testWidgets('purchase', (tester) async {
    await pump(tester, Scaffold(body: SafeArea(child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: PurchaseFormCard(request: const PurchaseFormRequest())))), const Size(390, 760));
    await save(tester, 'drawer_2_purchase');
    await tester.tap(find.byKey(const ValueKey('payOut')));
    await save(tester, 'drawer_3_menu');
  });

  testWidgets('expense', (tester) async {
    await pump(tester, const ExpensesPage(), const Size(390, 900));
    await save(tester, 'drawer_4_expense');
  });
}
