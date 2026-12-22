/// Preview screenshots of «المسودات» in the showcase (Saudi sample).
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/drafts_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/features/sales/sale_drafts.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/drafts_card.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart';
import 'package:material_ui/material_ui.dart';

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

  Future<ProviderContainer> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Showcase.start();
    addTearDown(Showcase.stop);
    final c = ProviderContainer(
      overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(Showcase.active.value!)],
    );
    addTearDown(c.dispose);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (_, w) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: w!)),
            home: const Scaffold(body: SalesScreen()),
          ),
        ),
      ),
    );
    await _settle(tester);
    final customers = (await tester.runAsync(() => c.read(customersRepoProvider).watchCustomers().first))!;
    final price = LocalCur.input(c.read(pricesStateProvider).value!.usdPerGram(22, Side.sell)!);
    SaleDraft draft(String id, String note, String weight, String? cust, List<PayLineDraft> lines) => SaleDraft(
      id: id, savedAt: DateTime.now(), date: c.read(todayProvider), dateAuto: true, karat: 22, priceText: price, priceAuto: true,
      weightText: weight, rateText: '', feeText: '', feeUsd: false, note: note, owedText: '', customerId: cust,
      lines: lines, pieces: const [], unit: LocalCur.value(1),
    );
    c.read(saleDraftsProvider.notifier)
      ..save(draft('a', 'سلسلة', '7.25', null, const [PayLineDraft(currency: Currency.sar)]))
      ..save(draft('b', 'خاتم', '4.10', customers.first.id, const [PayLineDraft(currency: Currency.sar, amountText: '1950')]));
    await _settle(tester);
    return c;
  }

  Future<void> show(WidgetTester tester, Finder f, double alignment) async {
    await Scrollable.ensureVisible(tester.element(f), alignment: alignment);
    await _settle(tester);
  }

  testWidgets('phone', (tester) async {
    final c = await pump(tester, const Size(390, 844));
    await show(tester, find.byType(DraftsCard), .3);
    await save(tester, 'phone_1_list');
    final d = c.read(saleDraftsProvider).first;
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await _settle(tester);
    await tester.enterText(find.byType(TextField).at(1), '4.10');
    FocusManager.instance.primaryFocus?.unfocus();
    await _settle(tester);
    await show(tester, find.byKey(const ValueKey('saleSaveDraft')), .9);
    await show(tester, find.byKey(const ValueKey('saleSaveDraft')), .9);
    await save(tester, 'phone_2_save');
    c.read(saleFormProvider.notifier).close();
    await _settle(tester);
    c.read(saleFormProvider.notifier).open(SaleFormRequest.draft(d));
    await _settle(tester);
    await show(tester, find.byType(SaleFormCard), 0);
    await save(tester, 'phone_3_edit');
    c.read(saleFormProvider.notifier).close();
    await _settle(tester);
    c.read(saleFormProvider.notifier).open(SaleFormRequest.draft(d, issue: true));
    await _settle(tester);
    await show(tester, find.text('إصدار الفاتورة'), .9);
    await save(tester, 'phone_4_issue');
  });

  testWidgets('desktop', (tester) async {
    await pump(tester, const Size(1280, 800));
    await save(tester, 'desktop_1_list');
  });
}
