/// Preview pictures of the 2026-12-29 fixes for مجوهرات الجود (Syrian market
/// on the Saudi base): «لوحة المالك» and «الأفرع» open in «أدوات المحل»,
/// «شاشة الأسعار» on a phone standing upright and on a TV lying flat, and
/// «الأسعار ومصدرها» in the lira. TradingView's widgets need a browser, so
/// off the web their places show the frame (the chart card's note, the
/// shop's ounce). Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/fixes-1229b flutter test --run-skipped --tags screenshots test/screenshots/joud_fix1229_preview_test.dart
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
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/features/diamond/price_board.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

/// The charcoal option: the black business card as the whole app.
const _dark = {
  'bg': '#1E1D1B',
  'card': '#282624',
  'line': '#3D3A36',
  'soft': '#33302D',
  'text': '#F3EEE6',
  'label': '#B8AFA3',
  'value': '#E9E2D6',
  'primary': '#D4AF5A',
  'primary_press': '#B8963F',
  'danger': '#E58A75',
  'ok': '#9DBF6E',
  'on_primary': '#1E1D1B',
};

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

  Future<void> pump(WidgetTester t, Widget home, {required bool dark, Size size = const Size(390, 844), Role? role = Role.owner, bool animate = false, bool usdHint = true}) async {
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
    final b = FakeBackend(signedInAs: role, seed: false);
    // The shop's tools as the server opens them for مجوهرات الجود (all on).
    b.branches = BranchStore(b);
    b.features.openForDemo({...Features.defaultOpen, Features.branches, Features.branchTransfer, Features.ownerPanel, Features.displayPieces, Features.priceScreen, ...Features.diamond});
    final until = b.clock.now().add(const Duration(days: 5));
    final ymd = '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
    b.license.set(LicenseState(info: LicenseInfo(type: LicenseType.until, until: ymd, plan: 'trial'), checkedAt: b.clock.now()));
    if (!usdHint) await b.settings.save(b.settings.current.withUsdHint(false));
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
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: !animate),
              child: Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: child!)),
            ),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
  }

  Widget board({required bool dark}) => Consumer(builder: (_, ref, _) {
        final shop = ref.watch(shopConfigProvider);
        return PriceBoard(BoardData(
          gold: const {24: (17000, 17300), 22: (15560, 15860), 21: (14450, 14750), 18: (12300, 12600)},
          at: DateTime(2026, 12, 29, 21, 40),
          logo: GoldLogo(width: 300, maskAsset: shop.logoMaskAsset),
          currency: 'ل.س',
          dark: dark,
          shopName: shop.nameAr,
          lira: true,
          fx: (142, 143),
          ounce: 4369.6,
        ));
      });

  Future<void> openGroup(WidgetTester t, String id) async {
    for (final e in find.byKey(ValueKey('groupHeader_$id')).evaluate().toList()) {
      (e.widget as GestureDetector).onTap!();
    }
    await _settle(t);
  }

  for (final dark in [false, true]) {
    final tag = dark ? 'dark' : 'light';
    testWidgets('settings: the shop tools, the owner panel and branches open $tag', (t) async {
      await pump(t, const Scaffold(body: SettingsScreen()), dark: dark, size: const Size(390, 1000));
      await openGroup(t, 'tools');
      await save(t, 'settings_tools_open_$tag');
    });
    testWidgets('price screen, phone upright $tag', (t) async {
      await pump(t, board(dark: dark), dark: dark, size: const Size(540, 1110));
      await save(t, 'price_screen_phone_$tag');
    });
    testWidgets('price screen, TV $tag', (t) async {
      await pump(t, board(dark: dark), dark: dark, size: const Size(960, 540));
      await save(t, 'price_screen_tv_$tag');
    });
  }
  testWidgets('prices page in the lira: the metals authority, no Telegram', (t) async {
    await pump(t, const PricesPage(), dark: false, size: const Size(390, 1500));
    await save(t, 'prices_page_syrian');
  });
}
