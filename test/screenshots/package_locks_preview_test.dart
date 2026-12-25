/// Preview screenshots of the packages' locks (v172) in a Saudi shop.
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/package_locks_preview_test.dart
///
/// `PREVIEW_SHOP=<id>` shows another shop, after `dart tool/shop_identity.dart <id>`.
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _loadFonts() async {
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  const plex = ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Medium.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf'];
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': plex,
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'],
    for (final f in ['Roboto', 'FlutterTest', 'Ahem', 'sans-serif', 'system-ui', 'Segoe UI', 'Arial', 'Noto Sans', 'Noto Sans Arabic']) f: plex,
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(File(p).readAsBytes().then(ByteData.sublistView));
    }
    try {
      await loader.load();
    } catch (_) {}
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 3; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  final id = Platform.environment['PREVIEW_SHOP'] ?? 'dar_dahab';
  final shop = ShopConfig.fromJson(id, {
    ...(jsonDecode(File('shops/$id/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
    if (id == 'dar_dahab') 'name_ar': 'محل تجريبي',
    'country': 'SA',
  });
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester t, String name) async {
    // Photos are decoded outside the fake clock.
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<ProviderContainer> pump(WidgetTester t, Size size, {required Map<String, Object?> answer}) async {
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final b = FakeBackend(signedInAs: Role.owner, seed: false);
await b.features.apply(answer, now: DateTime.utc(2027, 1, 10));
    b.pieces.seed();
    final gold = const WorldGoldParser().parse('{"spot_usd_oz": 4350}') as GoldOk; // sample price
    b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.world, gold: gold.byKarat));
    b.customersT['c1'] = Customer.create(name: 'أبو خالد', phone: '0500000000');
    for (final (i, (w, m)) in [(4.1, PayMethod.mada), (12.4, PayMethod.visa), (2.85, PayMethod.cash)].indexed) {
      final p = gold.byKarat[21]!.usdSell;
      final usd = ((p + 9) * w * 3.75).round() / 3.75;
      await b.sales.add(Sale(
        id: 's$i', date: b.clock.today(), karat: 21, price: p, weight: w, receivedUsd: usd, note: ['محبس سادة', 'سوار مبروم', 'خاتم ناعم'][i],
        payments: [PaymentLine(method: m, currency: Currency.sar, amount: usd * 3.75, perUsd: 3.75)],
      ));
    }
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudi: true, fetch: (_) async => '')),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            routerConfig: buildRouter(auth: b.auth),
          ),
        ),
      ),
    );
    await _settle(t);
    return ProviderScope.containerOf(t.element(find.byType(Navigator).first));
  }

  const keys = ['cashbox', 'expenses', 'customers', 'reports', 'zakat', 'whatsapp', 'zatca', 'settings_tools', 'auto_prices', 'display_pieces', 'sale_drafts', 'workshop'];
  Map<String, Object?> without(Set<String> closed, {Map<String, Object?>? limits, List<int>? karats}) => {
    'open': [for (final k in keys) if (!closed.contains(k)) k],
    'known': keys,
    'limits': ?limits,
    'karats': ?karats,
  };

  testWidgets('settings and tabs', (t) async {
    await pump(t, const Size(390, 844), answer: without({'cashbox', 'expenses', 'zakat', 'reports', 'customers'}));
    await t.tap(find.text('التقارير').last);
    await save(t, 'locks_reports');
    await t.tap(find.text('الإعدادات').last);
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
    await save(t, 'locks_settings');
  });

  testWidgets('sending closed', (t) async {
    await pump(t, const Size(390, 2600), answer: without({'whatsapp'}));
    await t.tap(find.text('محبس سادة'));
    await _settle(t);
    await t.tap(find.text('إرسال الفاتورة').first);
    await _settle(t);
    await save(t, 'locks_whatsapp');
    expect(find.text('إرسال الفواتير غير مفعّل لهذا المحل'), findsOneWidget);
  });
}
