/// Preview pictures of «ثبّت التطبيق» for مجوهرات الجود: the pill on the
/// sign-in screen, the row in Settings, and the guide of each device (iPhone,
/// iPad, Mac Safari) with the browser's own bar drawn round the page, and the
/// arrow's movement as frames.
/// Skipped in the normal run; generate with:
///
///   dart tool/shop_identity.dart al_joud   (the shop's pictures in the app; undo with git checkout)
///   PREVIEW_DIR=/mnt/project-files/aljoud/previews/install-1230 flutter test --run-skipped --tags screenshots test/screenshots/joud_install_preview_test.dart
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
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/install/install_button.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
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

/// The browser's own bar round the page, drawn for the picture only: where
/// the arrow points.
enum _Frame { iphone, ipad, mac, none }

class _BrowserBar extends StatelessWidget {
  const _BrowserBar(this.frame);
  final _Frame frame;

  @override
  Widget build(BuildContext context) {
    const bar = Color(0xFFEDEDED), icon = Color(0xFF0A84FF);
    Widget address(double w) => Container(
      width: w,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
      child: Text(
        'aljoud.app',
        textDirection: TextDirection.ltr,
        style: TextStyle(fontSize: 13, color: Color(0xFF333333)),
      ),
    );
    return DefaultTextStyle(
      style: TextStyle(fontFamily: AppFonts.body, color: Colors.black87),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: switch (frame) {
          _Frame.iphone => Container(
            height: 86,
            color: bar,
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 30),
            child: Column(
              children: [
                address(360),
                const SizedBox(height: 6),
                const Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Icon(Icons.chevron_left_rounded, color: icon),
                      Icon(Icons.chevron_right_rounded, color: Color(0xFFB0B0B0)),
                      Icon(Icons.ios_share_rounded, color: icon),
                      Icon(Icons.menu_book_outlined, color: icon),
                      Icon(Icons.copy_all_rounded, color: icon),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _Frame.ipad => Container(
            height: 50,
            color: bar,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.view_sidebar_outlined, color: icon),
                const SizedBox(width: 18),
                const Icon(Icons.chevron_left_rounded, color: icon),
                const Icon(Icons.chevron_right_rounded, color: Color(0xFFB0B0B0)),
                const Spacer(),
                address(380),
                const Spacer(),
                const Icon(Icons.ios_share_rounded, color: icon),
                const SizedBox(width: 18),
                const Icon(Icons.add_rounded, color: icon),
                const SizedBox(width: 18),
                const Icon(Icons.copy_all_rounded, color: icon),
              ],
            ),
          ),
          _Frame.mac => Container(
            height: 28,
            color: const Color(0xFFE4E4E4),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: const Row(
              children: [
                Icon(Icons.apple, size: 16, color: Colors.black87),
                SizedBox(width: 16),
                Text(
                  'Safari',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.black87),
                ),
                SizedBox(width: 16),
                Text('ملف', style: TextStyle(fontSize: 13, color: Colors.black87)),
                SizedBox(width: 16),
                Text('تعديل', style: TextStyle(fontSize: 13, color: Colors.black87)),
                SizedBox(width: 16),
                Text('عرض', style: TextStyle(fontSize: 13, color: Colors.black87)),
                SizedBox(width: 16),
                Text('السجل', style: TextStyle(fontSize: 13, color: Colors.black87)),
              ],
            ),
          ),
          _Frame.none => const SizedBox.shrink(),
        },
      ),
    );
  }
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/install-1230';
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  final shop = ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });
  tearDown(() => InstallButtons.debugWay = null);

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

  FakeBackend backend({Role? role = Role.owner}) {
    final b = FakeBackend(signedInAs: role, openTools: true);
    b.license.set(
      LicenseState(
        info: const LicenseInfo(type: LicenseType.until, until: '2027-01-04', plan: 'trial'),
        checkedAt: b.clock.now(),
      ),
    );
    b.snapshotsT.add(PriceSnapshot(id: 's', takenAt: b.clock.now(), source: PriceSourceKind.spToday, gold: const {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650)}));
    return b;
  }

  /// The app as a page, with the browser's bar drawn where the browser puts it.
  Future<void> pump(WidgetTester t, Widget home, {bool dark = false, Size size = const Size(390, 844), _Frame frame = _Frame.none, Role? role = Role.owner, Widget? over}) async {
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
    final b = backend(role: role);
    final theme = buildTheme(dark ? shop.darkColors : shop.colors);
    final app = ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
        pricesServiceProvider.overrideWithValue(LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => '')),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        appVersionProvider.overrideWithValue('1.3.42'),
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
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: DisplayCurrencyScope(
              child: Stack(
                children: [
                  child!,
                  if (over != null) ...[Positioned.fill(child: ColoredBox(color: Colors.black.withValues(alpha: .55))), Positioned.fill(child: over)],
                ],
              ),
            ),
          ),
        ),
        home: home,
      ),
    );
    final down = frame == _Frame.iphone;
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              if (!down) _BrowserBar(frame),
              Expanded(child: app),
              if (down) _BrowserBar(frame),
            ],
          ),
        ),
      ),
    );
    await _settle(t);
  }

  testWidgets('sign-in pill light', (t) async {
    InstallButtons.debugWay = InstallWay.iphoneShare;
    await pump(t, const LoginScreen(), role: null);
    await save(t, '01_signin_pill_light');
  });
  testWidgets('sign-in pill dark', (t) async {
    InstallButtons.debugWay = InstallWay.prompt;
    await pump(t, const LoginScreen(), role: null, dark: true);
    await save(t, '02_signin_pill_dark');
  });
  testWidgets('settings row', (t) async {
    InstallButtons.debugWay = InstallWay.iphoneShare;
    await pump(t, const Scaffold(body: SettingsScreen()), size: const Size(390, 1500));
    for (final e in find.byKey(const ValueKey('groupHeader_app')).evaluate().toList()) {
      (e.widget as GestureDetector).onTap!();
    }
    await _settle(t);
    await t.scrollUntilVisible(find.text('ثبّت التطبيق'), 200, scrollable: find.byType(Scrollable).first);
    await _settle(t);
    await save(t, '03_settings_row');
  });
  // The arrow's cycle, as frames (made into a short GIF afterwards).
  for (final (i, phase) in [0.0, .17, .33, .5, .67, .83].indexed) {
    testWidgets('iphone guide frame $i', (t) async {
      InstallButtons.debugWay = InstallWay.iphoneShare;
      await pump(
        t,
        const LoginScreen(),
        role: null,
        frame: _Frame.iphone,
        over: InstallGuide(way: InstallWay.iphoneShare, phase: phase),
      );
      await save(t, i == 0 ? '04_iphone_guide' : 'frames/iphone_$i');
      if (i == 0) {
        File('$out/frames/iphone_0.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(File('$out/04_iphone_guide.png').readAsBytesSync());
      }
    });
  }
  testWidgets('iphone 26 guide', (t) async {
    await pump(
      t,
      const LoginScreen(),
      role: null,
      frame: _Frame.iphone,
      over: const InstallGuide(way: InstallWay.iphoneMore, phase: .5),
    );
    await save(t, '05_iphone_safari26_guide');
  });
  testWidgets('ipad guide', (t) async {
    await pump(
      t,
      const LoginScreen(),
      role: null,
      size: const Size(820, 1180),
      frame: _Frame.ipad,
      over: const InstallGuide(way: InstallWay.ipadShare, phase: .5),
    );
    await save(t, '06_ipad_guide');
  });
  testWidgets('mac safari guide', (t) async {
    await pump(
      t,
      const LoginScreen(),
      role: null,
      size: const Size(1280, 800),
      frame: _Frame.mac,
      over: const InstallGuide(way: InstallWay.macDock, phase: .5),
    );
    await save(t, '07_mac_safari_guide');
  });
  testWidgets('iphone guide dark', (t) async {
    await pump(
      t,
      const LoginScreen(),
      role: null,
      dark: true,
      frame: _Frame.iphone,
      over: const InstallGuide(way: InstallWay.iphoneShare, phase: .5),
    );
    await save(t, '08_iphone_guide_dark');
  });
  testWidgets('android guide (no offer yet)', (t) async {
    await pump(t, const LoginScreen(), role: null, over: const InstallGuide(way: InstallWay.androidMenu, phase: .5));
    await save(t, '09_android_steps_fallback');
  });
}
