/// Preview pictures of «الورشة» in the books (the Saudi base, shop al_joud):
/// the delivery sheet of a custom order, the repair form with the shop gold
/// added, and the stock page with its workshop lines. Skipped in the normal
/// run; generate with:
///
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/workshop flutter test --run-skipped --tags screenshots test/screenshots/workshop_books_preview_test.dart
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
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/workshop/order_delivery_sheet.dart';
import 'package:gold_shop_app/features/workshop/orders_view.dart';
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
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/workshop';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  final shop = ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester t, String name) async {
    await _settle(t);
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await t.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// The trial shop's sample: one customer, two workshops and their moves.
  FakeBackend data() {
    final b = FakeBackend(signedInAs: Role.owner, seed: false, showcase: true);
    b.features.openForDemo({Features.workshop, Features.customOrders, Features.repairs, Features.customers});
    b.customersT['c1'] = Customer(id: 'c1', name: 'أم خالد', phone: '0933111222', createdAt: b.clock.now());
    b.workshopsT['w1'] = Workshop(id: 'w1', name: 'ورشة أبو سمير', lossRate: .085, createdAt: b.clock.now());
    b.openingT.addAll({24: 25, 21: 150, 18: 40});
    WorkshopMove mv(String id, String date, MoveKind k, double w, {double loss = 0}) =>
        WorkshopMove(id: id, workshopId: 'w1', date: date, kind: k, karat: 21, weight: w, loss: loss, createdAt: b.clock.now(), createdBy: 'u-owner');
    for (final m in [mv('m1', '2026-11-01', MoveKind.goldOut, 120), mv('m2', '2026-11-04', MoveKind.workIn, 78.5, loss: 1.5)]) {
      b.workshopMovesT[m.id] = m;
    }
    b.ordersT['r1'] = ShopOrder(id: 'r1', kind: OrderKind.repair, date: '2026-11-03', title: 'إسوارة', customerId: 'c1', karat: 21, weight: 12, problem: 'لحام وتكبير', price: 10, deposit: 5, addedKarat: 21, addedWeight: 1.5, addedCharge: 140, status: OrderStatus.atWorkshop, createdAt: b.clock.now());
    b.ordersT['o1'] = ShopOrder(id: 'o1', kind: OrderKind.custom, date: '2026-11-01', title: 'خاتم خطوبة باسم', customerId: 'c1', karat: 21, weight: 5, deposit: 100, price: 520, status: OrderStatus.ready, workshopId: 'w1', createdAt: b.clock.now());
    return b;
  }

  Future<FakeBackend> pump(WidgetTester t, Widget home, {Size size = const Size(390, 844)}) async {
    // A Syrian shop on the Saudi base, as main() sets it.
    HomeShop.saudi = shop.saudiBase;
    HomeShop.country = shop.country;
    Terms.saudi = HomeShop.saudiByDefault;
    AppMarket.current = Market.syria;
    addTearDown(() {
      HomeShop.saudi = Terms.saudi = false;
      HomeShop.country = '';
      AppMarket.current = Market.syria;
    });
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final b = data();
    b.snapshotsT.add(PriceSnapshot(id: 's', takenAt: b.clock.now(), source: PriceSourceKind.spToday,
        gold: const {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650), 18: KaratPrice(usdBuy: 77, usdSell: 81, sypBuy: 14000, sypSell: 14270)}));
    b.snapshotsT.add(PriceSnapshot(id: 'f', takenAt: b.clock.now(), source: PriceSourceKind.telegram, fx: const FxRate(buy: 110, sell: 112)));
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => '')),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            appVersionProvider.overrideWithValue('1.3.40'),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            ),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
    return b;
  }

  testWidgets('delivery sheet of a custom order', (t) async {
    const go = ValueKey('go');
    final b = await pump(t, Scaffold(body: Consumer(builder: (ctx, ref, _) {
      final o = ref.watch(dataBackendProvider).orders;
      return Center(child: TextButton(key: go, onPressed: () async => showDeliverySheet(ctx, await o.watchOrders(OrderKind.custom).first.then((l) => l.first)), child: const Text('go')));
    })));
    expect(b.ordersT, isNotEmpty);
    await t.tap(find.byKey(go));
    await _settle(t);
    await t.enterText(find.byKey(const ValueKey('deliverWeight')), '5.2');
    await save(t, 'workshop_delivery_sheet');
  });

  testWidgets('repair form with the shop gold', (t) async {
    late ShopOrder r;
    await pump(t, Scaffold(body: Consumer(builder: (ctx, ref, _) {
      final b = (ref.watch(dataBackendProvider).orders as FakeOrders).b;
      r = b.ordersT['r1']!;
      return SingleChildScrollView(padding: const EdgeInsets.all(16), child: OrderFormCard(kind: OrderKind.repair, editing: r, workshops: b.workshopsT.values.toList(), onClose: () {}));
    })), size: const Size(390, 1000));
    await save(t, 'workshop_repair_form');
  });

  testWidgets('stock page with the workshop lines', (t) async {
    await pump(t, const StockPage(), size: const Size(390, 1250));
    await save(t, 'workshop_stock_page');
  });
}
