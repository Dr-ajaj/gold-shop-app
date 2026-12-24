/// Preview screenshots of «قراءة الباركود» in a Saudi shop.
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/piece_code_preview_test.dart
///
@Tags(['screenshots'])
library;

import 'dart:async';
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
import 'package:gold_shop_app/features/pieces/code_camera.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sale_drafts.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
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

/// What the camera shows and reads in these pictures.
var seen = '1002';
var camera = true;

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

  Future<ProviderContainer> pump(WidgetTester t, Widget home, Size size) async {
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final b = FakeBackend(signedInAs: Role.owner, seed: false);
    b.features.openForDemo({Features.displayPieces, Features.pieceBarcode, Features.saleDrafts});
    b.pieces.seed();
    final gold = const WorldGoldParser().parse('{"spot_usd_oz": 4350}') as GoldOk; // sample price
    b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.world, gold: gold.byKarat));
    await b.customers.add(Customer.create(name: 'أبو خالد', phone: '0500000000'));
    for (final (i, (w, m)) in [(4.1, PayMethod.mada), (12.4, PayMethod.visa), (2.85, PayMethod.cash)].indexed) {
      final p = gold.byKarat[21]!.usdSell;
      final usd = ((p + 9) * w * 3.75).round() / 3.75;
      await b.sales.add(Sale(
        id: 's$i', date: b.clock.today(), karat: 21, price: p, weight: w, receivedUsd: usd, note: ['محبس سادة', 'سوار مبروم', 'خاتم ناعم'][i],
        payments: [PaymentLine(method: m, currency: Currency.sar, amount: usd * 3.75, perUsd: 3.75)],
      ));
    }
    await b.drafts.save(SaleDraft(
      id: 'd', savedAt: b.clock.now(), date: b.clock.today(), dateAuto: true, karat: 18, priceText: '393.4', priceAuto: true, weightText: '3.2', rateText: '',
      feeText: '', feeUsd: true, note: 'خاتم مشغول', owedText: '', customerId: null, unit: 3.75,
      lines: const [PayLineDraft(method: PayMethod.mada, currency: Currency.sar)], pieces: const [],
    ).toRow());
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudi: true, fetch: (_) async => '')),
            codeCameraProvider.overrideWithValue(!camera ? null : (on) => GestureDetector(key: const ValueKey('camera'), onTap: () => on(seen), child: _Tag(seen))),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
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
    await _settle(t);
    return ProviderScope.containerOf(t.element(find.byWidget(home)));
  }

  Future<ProviderContainer> openSale(WidgetTester t, Size size) async {
    final c = await pump(t, const Scaffold(body: SalesScreen()), size);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await _settle(t);
    await t.ensureVisible(find.byKey(const ValueKey('saleReadCode')));
    await _settle(t);
    return c;
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await _settle(t);
  }

  const phone = Size(390, 844);
  testWidgets('phone: read and fill', (t) async {
    await openSale(t, phone);
    await save(t, 'code_1_button');
    await tap(t, 'saleReadCode');
    await save(t, 'code_2_camera');
    await tap(t, 'camera');
    unawaited(Scrollable.ensureVisible(t.element(find.byKey(const ValueKey('selectedPiece'))), alignment: .35));
    await _settle(t);
    await save(t, 'code_3_filled');
  });
  testWidgets('phone: new tag', (t) async {
    seen = '6281234001240';
    addTearDown(() => seen = '1002');
    await openSale(t, phone);
    await tap(t, 'saleReadCode');
    await tap(t, 'camera');
    await save(t, 'code_4_new');
  });
  testWidgets('windows', (t) async {
    camera = false;
    addTearDown(() => camera = true);
    await openSale(t, const Size(1280, 800));
    await save(t, 'code_5_desktop');
    await tap(t, 'saleReadCode');
    await save(t, 'code_6_desktop_sheet');
  });
}

/// Stands for the live camera picture: a sample gold tag.
class _Tag extends StatelessWidget {
  const _Tag(this.code);
  final String code;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF3A332A),
    child: Center(
      child: Transform.rotate(
        angle: -.05,
        child: Container(
          width: 218,
          height: 104,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: const Color(0xFFFAF7F0), borderRadius: BorderRadius.circular(6)),
          child: Row(
            textDirection: TextDirection.ltr,
            children: [
              QrImageView(data: code, size: 84, padding: EdgeInsets.zero),
              const SizedBox(width: 10),
              Expanded(child: Text(code, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.black))),
            ],
          ),
        ),
      ),
    ),
  );
}
