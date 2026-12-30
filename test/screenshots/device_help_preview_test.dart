/// Pictures of «اطلب الموافقة من الدعم» on the waiting-device screen and of
/// «تم قبول طلبك، تفضل إلى المحادثة» (Saudi base, v202). Skipped normally:
///
///   PREVIEW_DIR=… flutter test --run-skipped --tags screenshots test/screenshots/device_help_preview_test.dart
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
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/support_chat/support_notice.dart';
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
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/device-help';
  final shop = ShopConfig.fromJson('al_joud', (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>(), dir: 'shops/al_joud');
  const shot = ValueKey('screenshotRoot');
  Finder k(String key) => find.byKey(ValueKey(key));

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

  Future<void> pump(WidgetTester t, FakeBackend b, Widget home, {double h = 760}) async {
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);
    t.view.physicalSize = Size(390, h) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final theme = buildTheme(shop.colors);
    await t.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: ProviderScope(
          overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(DataBackend.fake(b))],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
            home: home,
          ),
        ),
      ),
    );
    await _settle(t);
  }

  testWidgets('waiting device: before and after «اطلب الموافقة من الدعم»', (t) async {
    final b = FakeBackend(signedInAs: Role.sales, seed: false);
    b.auth.publish(const AuthState(AuthStatus.blocked, email: 'salem@aljoud.example', deviceState: 'pending'));
    await pump(t, b, const LoginScreen(), h: 900);
    await save(t, 'shop_1_pending_before');
    await t.enterText(k('deviceHelpNote'), 'موظف جديد، جهاز الكاشير');
    await t.tap(k('deviceHelpAsk'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await save(t, 'shop_2_pending_sent');
  });

  testWidgets('support accepted: the account sheet and «مراسلة الدعم»', (t) async {
    final b = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.acceptAfter = null;
    await b.supportSessions.request('سعر عيار 21 لا يتحدّث');
    b.supportSessions.accept();
    await pump(t, b, const Scaffold(body: SafeArea(child: Align(alignment: AlignmentDirectional.topStart, child: Padding(padding: EdgeInsets.all(16), child: AccountChip())))));
    await t.pump(SupportWatch.waiting);
    await _settle(t);
    await save(t, 'shop_3_accepted_chip');
    await t.tap(find.byType(AccountChip));
    await _settle(t);
    await save(t, 'shop_4_accepted_sheet');
  });

  testWidgets('support accepted: the settings row', (t) async {
    final b = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.acceptAfter = null;
    await b.supportSessions.request('');
    b.supportSessions.accept();
    await pump(t, b, const Scaffold(body: SettingsScreen()), h: 1700);
    await _settle(t);
    final row = find.text('تم قبول طلبك، تفضل إلى المحادثة');
    if (row.evaluate().isNotEmpty) await t.ensureVisible(row.first);
    await save(t, 'shop_5_accepted_settings');
  });
}
