/// Pictures of «الدعم الفني» as a session (v201) for the owner to look at:
/// request, waiting, chat, ended, not available. Skipped in the normal run:
///
///   PREVIEW_DIR=… flutter test --run-skipped --tags screenshots test/screenshots/support_session_preview_test.dart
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
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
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
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/support-chat';
  final shop = ShopConfig.fromJson('al_joud', (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>(), dir: 'shops/al_joud');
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

  Future<FakeBackend> pump(WidgetTester t) async {
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);
    t.view.physicalSize = const Size(390, 760) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final b = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.acceptAfter = null;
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
            home: const SupportChatPage(),
          ),
        ),
      ),
    );
    await _settle(t);
    return b;
  }

  Finder k(String key) => find.byKey(ValueKey(key));

  testWidgets('customer: request → waiting → chat → ended; not available', (t) async {
    final b = await pump(t);
    await save(t, 'customer_1_request');
    await t.enterText(k('supSubject'), 'سعر عيار 21 ما عم يتحدث');
    await t.tap(k('supRequest'));
    await _settle(t);
    await save(t, 'customer_2_waiting');
    b.supportSessions.accept();
    await t.pump(const Duration(seconds: 5));
    await _settle(t);
    final at = b.clock.now();
    b.supportChat.messages.add(SupportMessage(id: 'd0', body: 'أهلاً وسهلاً، معك الدعم الفني. كيف فيني ساعدك؟', fromDeveloper: true, at: at));
    await t.pump(const Duration(seconds: 7));
    await _settle(t);
    await t.enterText(k('supText'), 'السلام عليكم، سعر عيار 21 واقف من الصبح');
    await t.pump();
    await t.tap(k('supSend'));
    await _settle(t);
    b.supportChat.messages
      ..removeLast()
      ..add(SupportMessage(id: 'd1', body: 'تمام، عم شوف المصدر هلق وبرجعلك خلال دقائق', fromDeveloper: true, at: at));
    await t.pump(const Duration(seconds: 7));
    await _settle(t);
    await save(t, 'customer_3_chat');
    b.supportSessions.end();
    await t.pump(const Duration(seconds: 5));
    await _settle(t);
    await save(t, 'customer_4_ended');
    await t.tap(k('supDone'));
    await _settle(t);
    await t.tap(k('supRequest'));
    await _settle(t);
    b.supportSessions.expire();
    await t.pump(const Duration(seconds: 5));
    await _settle(t);
    await save(t, 'customer_5_unavailable');
  });
}
