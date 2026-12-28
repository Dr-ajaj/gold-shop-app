/// Preview pictures of «الثيم» (light / dark and the circle mid-way), the
/// renamed extra tools, «مناسباتك», «مبيعات المواسم», the folded stock cards
/// and the install notice, for مجوهرات الجود (shops/al_joud).
/// Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/tools flutter test --run-skipped --tags screenshots test/screenshots/tools_preview_test.dart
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
import 'package:gold_shop_app/core/theme/theme_reveal.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/diamond/seasons_page.dart';
import 'package:gold_shop_app/features/diamond/vip_page.dart';
import 'package:gold_shop_app/features/install/install_hint.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/settings/widgets/theme_switch.dart';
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
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/tools';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  final shop = ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');
  // Most tools open; the branches and the album closed, to show their locks.
  final open = {...Features.defaultOpen, ...Features.diamond, Features.daySummary, Features.displayPieces}..remove(Features.album);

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

  FakeBackend backend() {
    final b = FakeBackend(signedInAs: Role.owner, openTools: true);
    b.diamond.seed();
    b.openingT.addAll({18: 420, 21: 1850, 24: 260});
    b.license.set(LicenseState(info: const LicenseInfo(type: LicenseType.until, until: '2027-01-04', plan: 'trial'), checkedAt: b.clock.now()));
    b.snapshotsT.add(PriceSnapshot(id: 's', takenAt: b.clock.now(), source: PriceSourceKind.spToday,
        gold: const {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650), 18: KaratPrice(usdBuy: 77, usdSell: 81, sypBuy: 14000, sypSell: 14270), 24: KaratPrice(usdBuy: 103, usdSell: 108, sypBuy: 18700, sypSell: 19000)}));
    b.snapshotsT.add(PriceSnapshot(id: 'f', takenAt: b.clock.now(), source: PriceSourceKind.telegram, fx: const FxRate(buy: 110, sell: 112)));
    b.settingsV = b.settingsV.withDisplayCurrency(DisplayCurrency.syp).withCustomSeasons(const [CustomSeason(id: 'w', name: 'موسم الأعراس', from: '2026-07-01', to: '2026-08-31')]);
    return b;
  }

  Widget app(FakeBackend b, Widget home, {required bool dark}) {
    final theme = buildTheme(dark ? shop.darkColors : shop.colors);
    return ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
        pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => '')),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        appVersionProvider.overrideWithValue('1.3.41'),
        openFeaturesProvider.overrideWith((_) => Stream.value(open)),
        darkThemeProvider.overrideWithValue(dark),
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
    );
  }

  Future<void> setUpShop(WidgetTester t, {Size size = const Size(390, 844)}) async {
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
  }

  Future<void> pump(WidgetTester t, Widget home, {required bool dark, Size size = const Size(390, 844), FakeBackend? b}) async {
    await setUpShop(t, size: size);
    await t.pumpWidget(RepaintBoundary(key: shot, child: app(b ?? backend(), home, dark: dark)));
    await _settle(t);
  }

  /// Opens a settings group by calling its header (also in a tree under another).
  Future<void> openGroup(WidgetTester t, String id) async {
    for (final e in find.byKey(ValueKey('groupHeader_$id')).evaluate().toList()) {
      (e.widget as GestureDetector).onTap!();
    }
    await _settle(t);
  }

  for (final dark in [false, true]) {
    final tag = dark ? 'dark' : 'light';
    testWidgets('settings $tag', (t) async {
      await pump(t, const Scaffold(body: SettingsScreen()), dark: dark);
      await openGroup(t, 'app');
      await save(t, '01_settings_app_$tag');
      await openGroup(t, 'app');
      await openGroup(t, 'extra');
      await save(t, '02_settings_extra_$tag');
      await openGroup(t, 'extra');
      await openGroup(t, 'tools');
      await save(t, '03_settings_tools_$tag');
    });
    testWidgets('home $tag', (t) async {
      await pump(t, const Scaffold(body: SalesScreen()), dark: dark);
      await save(t, '04_home_$tag');
    });
    testWidgets('stock $tag', (t) async {
      await pump(t, const StockPage(), dark: dark);
      await save(t, '07_stock_folded_$tag');
      await t.tap(find.byKey(const ValueKey('karatFold21')));
      await _settle(t);
      await save(t, '08_stock_open_$tag');
    });
  }

  testWidgets('karat pill dark', (t) async {
    await pump(t, const Scaffold(body: SalesScreen()), dark: true, size: const Size(390, 420));
    await save(t, '05_karat_pill_dark');
  });

  testWidgets('theme reveal mid-way', (t) async {
    final b = backend();
    await setUpShop(t);
    // Where the switch is, from a light screen with «التطبيق» open.
    await t.pumpWidget(RepaintBoundary(key: shot, child: app(b, const Scaffold(body: SettingsScreen()), dark: false)));
    await _settle(t);
    await openGroup(t, 'app');
    final center = t.getCenter(find.byType(ThemeSwitch));
    // The dark screen spreading from the switch, 45% of the way.
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: Stack(
          textDirection: TextDirection.rtl,
          children: [
            app(b, const Scaffold(body: SettingsScreen()), dark: true),
            ClipPath(clipper: RevealClip(center: center, t: .42, grow: true), child: app(b, const Scaffold(body: SettingsScreen()), dark: false)),
          ],
        ),
      ),
    );
    await _settle(t);
    await openGroup(t, 'app');
    await save(t, '06_theme_reveal_midway');
  });

  testWidgets('occasions', (t) async {
    await pump(t, const VipPage(), dark: false);
    await save(t, '09_occasions');
    await t.tap(find.byKey(const ValueKey('occasionAdd')));
    await _settle(t);
    await save(t, '10_occasion_form_customer');
    await t.tap(find.text('مناسبة أخرى').last);
    await _settle(t);
    await save(t, '11_occasion_form_other');
  });

  testWidgets('occasions dark', (t) async {
    await pump(t, const VipPage(), dark: true);
    await save(t, '09_occasions_dark');
  });

  testWidgets('top buyers in customers', (t) async {
    await pump(t, const Scaffold(body: CustomersScreen()), dark: false);
    await save(t, '12_customers_top_buyers');
  });

  testWidgets('seasons', (t) async {
    await pump(t, const SeasonsPage(), dark: false, size: const Size(390, 1100));
    await save(t, '13_seasons');
    await t.tap(find.byKey(const ValueKey('seasonAdd')));
    await _settle(t);
    await save(t, '14_season_form');
  });

  for (final (name, target) in [('android', InstallTarget.android), ('iphone', InstallTarget.iphone), ('desktop', InstallTarget.desktop)]) {
    for (final dark in [false, true]) {
      if (dark && name == 'desktop') continue;
      testWidgets('install $name ${dark ? 'dark' : 'light'}', (t) async {
        final size = name == 'desktop' ? const Size(1280, 800) : const Size(390, 844);
        await pump(
          t,
          Scaffold(
            body: Stack(
              children: [
                const SettingsScreen(),
                Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: .25))),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: InstallHintCard(target: target, onOpen: () {}, onNever: () {}))),
                ),
              ],
            ),
          ),
          dark: dark,
          size: size,
        );
        await save(t, '15_install_${name}_${dark ? 'dark' : 'light'}');
      });
    }
  }
}
