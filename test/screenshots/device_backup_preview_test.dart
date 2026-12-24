/// Preview screenshot of «النسخة اليومية على الجهاز».
/// Skipped in the normal run; generate with:
///
///   flutter test --run-skipped --tags screenshots test/screenshots/device_backup_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/backup/backup_vault_base.dart';
import 'package:gold_shop_app/features/admin/backup_key_button.dart';
import 'package:gold_shop_app/features/storage/storage_page.dart';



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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump(const Duration(milliseconds: 500));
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

  Future<void> pump(WidgetTester tester, Widget home, Size size, DeviceBackup backup) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final fake = FakeBackend(signedInAs: Role.owner, showcase: true, openTools: true);
    final theme = buildTheme(shop.colors);
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
            deviceBackupProvider.overrideWithValue(backup),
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
    await _settle(tester);
  }

  DeviceBackup make() => DeviceBackup(
    vault: MemoryVault(),
    shopId: 'dar_dahab',
    iterations: 10,
    snapshot: () => {
      'sales': List.filled(37, {}),
      'purchases': List.filled(10, {}),
      'customers': List.filled(21, {}),
      'expenses': List.filled(3, {}),
    },
  );
  const size = Size(390, 1250);

  testWidgets('card off, password, on, check', (tester) async {
    await pump(tester, const StoragePage(), size, make());
    await save(tester, 'backup_1_off');
    await tester.tap(find.byKey(const ValueKey('bkEnable')));
    await save(tester, 'backup_2_password');
    await tester.enterText(find.byKey(const ValueKey('bkPass1')), 'sample-pass');
    await tester.enterText(find.byKey(const ValueKey('bkPass2')), 'sample-pass');
    await tester.tap(find.byKey(const ValueKey('bkPassOk')));
    for (var i = 0; i < 6; i++) {
      await _settle(tester);
    }
    await save(tester, 'backup_3_on');
  });

  testWidgets('developer key', (tester) async {
    await pump(tester, const Scaffold(body: Center(child: Padding(padding: EdgeInsets.all(16), child: BackupKeyButton()))), const Size(390, 700), make());
    await save(tester, 'backup_4_key_button');
    await tester.tap(find.byKey(const ValueKey('adminBackupKey')));
    await save(tester, 'backup_5_key_dialog');
  });
}
