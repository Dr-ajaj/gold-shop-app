/// Preview screenshots of «الأجهزة» and the lock screens (Saudi demo).
///
///   flutter test --run-skipped --tags screenshots test/screenshots/devices_preview_test.dart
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
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/features/admin/license_gate.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/devices/devices_page.dart';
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

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
  const shot = ValueKey('screenshotRoot');

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> shoot(WidgetTester tester, String name, Widget home, {AuthState? auth}) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Showcase.start();
    addTearDown(Showcase.stop);
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    if (auth != null) f.auth.publish(auth);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(RepaintBoundary(
      key: shot,
      child: ProviderScope(
        overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (_, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
          home: home,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shot));
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('devices', (t) => shoot(t, '1_devices', const DevicesPage()));
  testWidgets('pending', (t) => shoot(t, '2_pending', const LoginScreen(), auth: const AuthState(AuthStatus.blocked, email: 'majed@gmail.com', deviceState: 'pending')));
  testWidgets('offline', (t) => shoot(t, '3_offline', LicenseLockedView(check: const LicenseCheck(LicenseVerdict.needsCheck), info: LicenseInfo.permanent, onRetry: () {}, onSignOut: () {}, onReadOnly: () {})));
}
