/// Preview pictures of 1.3.44 for مجوهرات الجود: the price screen of the app
/// lying and upright on a phone (TradingView's parts as on Android: the ounce
/// from the prices, the chart's card says where it is live), the settings
/// with «حاسبة زكاة الذهب» turned on and off, and the payment row of a sale
/// in «ل.س» on 360, 390 and 412 dp phones.
/// Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/pub-1230b flutter test --run-skipped --tags screenshots test/screenshots/joud_pub1230b_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/features/diamond/price_board.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show PayLineRow;
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_text_scale.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

const _dark = <String, String>{};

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
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/pub-1230b';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  ShopConfig config(bool dark) => ShopConfig.fromJson('al_joud', {...json, if (dark) 'colors': _dark}, dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> save(WidgetTester t, String name) async {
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

  Future<FakeBackend> pump(WidgetTester t, Widget home, {required bool dark, Size size = const Size(390, 844), Role? role = Role.owner, bool animate = false, bool usdHint = true, bool seed = false, double? scale, GoldSourcePref? gold, Uint8List? avatar, Set<String> closed = const {}, List<Override> more = const []}) async {
    final shop = config(dark);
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
    final b = FakeBackend(signedInAs: role, seed: seed, openTools: seed);
    // The shop's tools as the server opens them for مجوهرات الجود (all on).
    b.branches = BranchStore(b);
    b.features.openForDemo({...Features.defaultOpen, Features.workshop, Features.customOrders, Features.repairs, Features.branches, Features.branchTransfer, Features.ownerPanel, Features.displayPieces, Features.priceScreen, ...Features.diamond});
    final until = b.clock.now().add(const Duration(days: 5));
    final ymd = '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
    b.license.set(LicenseState(info: LicenseInfo(type: LicenseType.until, until: ymd, plan: 'trial'), checkedAt: b.clock.now()));
    if (closed.isNotEmpty) {
      final all = {...Features.defaultOpen, Features.workshop, Features.customOrders, Features.repairs, Features.branches, Features.branchTransfer, Features.ownerPanel, Features.displayPieces, Features.priceScreen, ...Features.diamond};
      await b.features.apply({'open': [for (final k in all) if (!closed.contains(k)) k], 'known': [...all]}, now: b.clock.now());
    }
    if (!usdHint) await b.settings.save(b.settings.current.withUsdHint(false));
    if (gold != null) await b.settings.save(b.settings.current.withGoldSource(gold));
    if (avatar != null) await b.avatars.save(b.auth.current.user!.id, avatar);
    // A day of prices for the chart.
    for (var i = 1; i <= 24; i++) {
      final s = 16650.0 - 140 * (i % 7) + 9 * i;
      b.snapshotsT.add(PriceSnapshot(id: 'h$i', takenAt: b.clock.now().subtract(Duration(hours: i)), source: PriceSourceKind.spToday,
          gold: {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: s - 300, sypSell: s)}));
    }
    b.snapshotsT.add(PriceSnapshot(id: 's', takenAt: b.clock.now(), source: PriceSourceKind.spToday,
        gold: const {24: KaratPrice(usdBuy: 102.4, usdSell: 104.1, sypBuy: 18690, sypSell: 19030), 22: KaratPrice(usdBuy: 94, usdSell: 95.4), 21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650), 18: KaratPrice(usdBuy: 77, usdSell: 81, sypBuy: 14000, sypSell: 14270)}));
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
            ...more,
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: !animate),
              child: Directionality(textDirection: TextDirection.rtl, child: AppTextScale(factor: scale, child: DisplayCurrencyScope(child: child!))),
            ),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
    return b;
  }



  BoardData board(ShopConfig shop) => BoardData(
    gold: const {24: (16500, 16800), 22: (14729, 15015), 21: (14300, 14600), 18: (12200, 12500)},
    at: DateTime(2026, 12, 30, 10, 31),
    logo: GoldLogo(width: 300, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
    currency: 'ل.س',
    dark: false,
    shopName: shop.nameAr,
    lira: true,
    fx: (142, 143),
    ounce: 3561.11,
  );
  for (final (name, size) in [('price_screen_landscape', Size(882, 411)), ('price_screen_portrait', Size(411, 845)), ('price_screen_tv', Size(960, 540))]) {
    testWidgets('price screen: $name fills the screen', (t) async {
      final shop = config(false);
      await pump(t, Builder(builder: (_) => PriceBoard(board(shop))), dark: false, size: size);
      expect(find.byKey(const ValueKey('boardTall')), size.height > size.width ? findsOneWidget : findsNothing);
      // The stage takes the screen's own shape: no empty band on either side.
      final stage = t.getSize(find.byType(FittedBox).first);
      expect(stage.width, closeTo(size.width, .01));
      expect(stage.height, closeTo(size.height, .01));
      await save(t, name);
    });
  }
  test('stage keeps the shape of the screen', () {
    for (final (w, h) in [(882.0, 411.0), (411.0, 845.0), (1920.0, 1080.0), (1024.0, 768.0), (800.0, 1000.0)]) {
      final (sw, sh) = boardStage(w, h);
      expect(sw / sh, closeTo(w / h, 1e-9));
      expect(h > w ? sw : sh, greaterThanOrEqualTo(1080));
    }
  });
  for (final (name, closed) in [('settings_zakat_on', <String>{}), ('settings_zakat_off', {Features.zakat})]) {
    testWidgets('settings: $name', (t) async {
      await pump(t, const Scaffold(body: SettingsScreen()), dark: false, seed: true, scale: saudiTextScale, closed: closed, size: const Size(390, 1500));
      final header = find.byKey(const ValueKey('groupHeader_tools'));
      if (header.evaluate().isNotEmpty) {
        await t.tap(header);
        await _settle(t);
      }
      expect(find.text('حاسبة زكاة الذهب'), closed.isEmpty ? findsOneWidget : findsNothing);
      await save(t, name);
    });
  }
  for (final w in [360.0, 390.0, 412.0]) {
    testWidgets('sale form payment row in «ل.س» at ${w.toInt()} dp', (t) async {
      await pump(t, const Scaffold(body: SalesScreen()), dark: false, seed: true, scale: saudiTextScale, size: Size(w, 800));
      final sell = find.text('+ بيع جديد');
      await Scrollable.ensureVisible(t.element(sell), alignment: .75);
      await _settle(t);
      await t.tap(sell);
      await _settle(t);
      final row = find.byType(PayLineRow).first;
      await Scrollable.ensureVisible(t.element(row), alignment: .3);
      await _settle(t);
      await t.tap(find.descendant(of: row, matching: find.text('\$')));
      await _settle(t);
      await t.tap(find.text('ل.س').last);
      await _settle(t);
      await t.enterText(find.descendant(of: row, matching: find.byType(TextField)), '140000');
      await _settle(t);
      // «ل.س» whole in its box.
      final text = find.descendant(of: row, matching: find.text('ل.س'));
      expect(text, findsOneWidget);
      final para = t.renderObject<RenderParagraph>(text);
      debugPrint('currency room ${para.constraints.maxWidth} need ${para.getMaxIntrinsicWidth(double.infinity)}');
      expect(para.didExceedMaxLines, isFalse);
      expect(para.size.width, greaterThanOrEqualTo(para.getMaxIntrinsicWidth(double.infinity) - .5));
      // The method's box still holds «شام كاش» whole; from 390 dp the amount
      // 140000 too (at 360 it scrolls inside its box while typed, as before).
      final method = t.renderObject<RenderParagraph>(find.descendant(of: row, matching: find.text('كاش')));
      final sham = TextPainter(text: TextSpan(text: 'شام كاش', style: (method.text as TextSpan).style), textDirection: TextDirection.rtl, textScaler: method.textScaler)..layout();
      debugPrint('method room ${method.constraints.maxWidth} need ${sham.width}');
      expect(method.constraints.maxWidth, greaterThanOrEqualTo(sham.width));
      final amount = t.getSize(find.descendant(of: row, matching: find.byType(TextField)));
      final digits = t.state<EditableTextState>(find.descendant(of: row, matching: find.byType(EditableText))).renderEditable;
      debugPrint('amount box ${amount.width} text room ${digits.size.width} need ${digits.getMaxIntrinsicWidth(double.infinity)}');
      if (w >= 390) expect(digits.size.width, greaterThanOrEqualTo(digits.getMaxIntrinsicWidth(double.infinity) - 2.5));
      await save(t, 'sale_payments_${w.toInt()}');
    });
  }
}
