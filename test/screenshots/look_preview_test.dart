/// «الشكل»: the main screens in the three looks. Generate with:
///   flutter test --run-skipped --tags screenshots test/screenshots/look_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/app_look.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';


const _phone = Size(390, 844);

Future<void> _loadFonts() async {
  Future<ByteData> f(String p) async => ByteData.sublistView(await File(p).readAsBytes());
  final sdk = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path; // …/flutter
  final icons = '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final families = <String, List<String>>{
    'IBM Plex Sans Arabic': [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ],
    'Noto Naskh Arabic': ['assets/fonts/NotoNaskhArabic-Variable.ttf'],
    'Montserrat': ['assets/fonts/Montserrat-Variable.ttf'],
    // The ★ of «وضع الخصوصية» (AppFonts.symbols; phones use their system
    // symbol font).
    AppFonts.symbols: ['/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'],
    // Text without a family uses the platform font on devices (Roboto /
    // system Arabic); the test default (FlutterTest) has no glyphs, so stand
    // in with the bundled Arabic font.
    for (final family in ['Roboto', 'FlutterTest'])
      family: [
        'assets/fonts/IBMPlexSansArabic-Regular.ttf',
        'assets/fonts/IBMPlexSansArabic-Medium.ttf',
        'assets/fonts/IBMPlexSansArabic-Bold.ttf',
      ],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  };
  for (final e in families.entries) {
    final loader = FontLoader(e.key);
    for (final p in e.value) {
      if (File(p).existsSync()) loader.addFont(f(p));
    }
    try {
      await loader.load();
    } catch (_) {
      // Still produce images without the font.
    }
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

  Future<void> pumpApp(WidgetTester tester, Size size, {FakeBackend? backend, bool disableAnimations = true}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = backend ?? FakeBackend(signedInAs: Role.owner);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            biometricProvider.overrideWithValue(_NoBiometric()),
            appVersionProvider.overrideWithValue('1.2.6'),
            // Offline: the forced-update gate fails open.
            updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
          ],
          child: MediaQuery(
            // No logo shimmer: a still frame.
            data: MediaQueryData(size: size, disableAnimations: disableAnimations),
            child: GoldShopApp(router: buildRouter(auth: fake.auth)),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Future<void> save(WidgetTester tester, String name) async {
    await _settle(tester);
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> goTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await _settle(tester);
  }

  for (final look in AppLook.values) {
    testWidgets('screens in ${look.name}', (tester) async {
      AppLookChoice.look.value = look;
      AppLookChoice.followSystem.value = false;
      addTearDown(() => AppLookChoice.look.value = AppLook.light);
      await pumpApp(tester, _phone);
      await save(tester, '${look.name}_1_home');
      final tabs = find.byType(BottomNav);
      expect(tabs, findsOneWidget);
      await goTab(tester, 'الزبائن');
      await save(tester, '${look.name}_2_customers');
      await goTab(tester, 'الورشة');
      await save(tester, '${look.name}_2b_workshop');
      await goTab(tester, 'التقارير');
      await save(tester, '${look.name}_3_reports');
      await goTab(tester, 'الإعدادات');
      await tester.tap(find.byKey(const ValueKey('groupHeader_app')));
      await _settle(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('row_حول التطبيق')));
      await _settle(tester);
      await save(tester, '${look.name}_4_settings');
      await tester.ensureVisible(find.byKey(const ValueKey('row_الشكل')));
      await _settle(tester);
      await tester.tapAt(tester.getTopRight(find.byKey(const ValueKey('row_الشكل'))) + const Offset(-70, 24));
      await _settle(tester);
      await save(tester, '${look.name}_5_sync');
      await tester.tapAt(const Offset(10, 10));
      await _settle(tester);
      for (final g in ['tools', 'team']) {
        await tester.ensureVisible(find.byKey(ValueKey('groupHeader_$g')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(ValueKey('groupHeader_$g')));
        await _settle(tester);
      }
      await tester.ensureVisible(find.byKey(const ValueKey('row_المخزون')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('row_المخزون')));
      await _settle(tester);
      await save(tester, '${look.name}_6_stock');
    });
  }
}

/// Lets images decode (real async) and animations finish.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 500));
  }
}

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}
