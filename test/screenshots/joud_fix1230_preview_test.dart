/// Preview pictures of the 2026-12-30 notes (second round) for مجوهرات الجود:
/// the month summary with «ل.س» on the left, «شراء» / «تبديل» after a tap on
/// the segment (date and grams kept), the account sheet with and without a
/// picture, and the barcode sheet as the web lays it out (camera box mocked).
/// Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/fix-1230 flutter test --run-skipped --tags screenshots test/screenshots/joud_fix1230_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:gold_shop_app/core/widgets/header_chips.dart' show AccountChip;
import 'package:gold_shop_app/data/avatar/avatar_shrink.dart';
import 'package:gold_shop_app/features/pieces/code_camera.dart';
import 'package:gold_shop_app/features/pieces/piece_scan.dart' show readCode;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_text_scale.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show SegControl;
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
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/fix-1230';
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

  Future<FakeBackend> pump(WidgetTester t, Widget home, {required bool dark, Size size = const Size(390, 844), Role? role = Role.owner, bool animate = false, bool usdHint = true, bool seed = false, double? scale, GoldSourcePref? gold, Uint8List? avatar, List<Override> more = const []}) async {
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


  Future<void> tapSeg(WidgetTester t, String label) async {
    await t.tap(find.descendant(of: find.byWidgetPredicate((w) => w is SegControl), matching: find.text(label)).first);
    await _settle(t);
  }

  testWidgets('month summary, «ل.س» on the left', (t) async {
    await pump(t, const Scaffold(body: SalesScreen()), dark: false, seed: true, scale: saudiTextScale);
    await t.tap(find.byKey(const ValueKey('periodNet')));
    await _settle(t);
    await save(t, 'month_summary_lira_left');
  });
  for (final (seg, name) in [('شراء', 'buy'), ('تبديل', 'exchange')]) {
    testWidgets('home, «$seg» tapped on the segment: date and grams stay', (t) async {
      await pump(t, const Scaffold(body: SalesScreen()), dark: false, seed: true, scale: saudiTextScale, animate: true);
      await tapSeg(t, seg);
      await save(t, 'home_${name}_after_tap');
    });
  }
  Future<Uint8List> photo(WidgetTester t) async => (await t.runAsync(() async => shrinkAvatar(File('assets/sample_pieces/bangle.jpg').readAsBytesSync())))!;
  testWidgets('account sheet, no picture yet (the add mark)', (t) async {
    await pump(t, const Scaffold(body: SalesScreen()), dark: false, seed: true, scale: saudiTextScale);
    await t.tap(find.byType(AccountChip).first);
    await _settle(t);
    await save(t, 'account_sheet_add_picture');
    await t.tap(find.byKey(const ValueKey('avatarEdit')));
    await _settle(t);
    await save(t, 'account_sheet_picture_choices');
  });
  testWidgets('account sheet and home chip with a picture', (t) async {
    final pic = await photo(t);
    await pump(t, const Scaffold(body: SalesScreen()), dark: false, seed: true, scale: saudiTextScale, avatar: pic, size: const Size(390, 600));
    await save(t, 'home_chip_with_picture');
    await t.tap(find.byType(AccountChip).first);
    await _settle(t);
    await save(t, 'account_sheet_with_picture');
  });
  testWidgets('barcode sheet as on the web (camera box mocked)', (t) async {
    Widget camera(ValueChanged<String> _) => const ColoredBox(
      color: Color(0xFF1C1A17),
      child: Center(child: Icon(Icons.qr_code_scanner_rounded, size: 64, color: Color(0x99FFFFFF))),
    );
    await pump(
      t,
      Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => readCode(c), child: const Text('open'))))),
      dark: false,
      scale: saudiTextScale,
      more: [codeCameraProvider.overrideWithValue(camera)],
    );
    await t.tap(find.text('open'));
    await _settle(t);
    await save(t, 'barcode_sheet_web');
  });
}
