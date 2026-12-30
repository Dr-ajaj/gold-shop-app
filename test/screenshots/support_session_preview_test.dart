/// Pictures of «الدعم الفني» as a session for the owner to look at:
/// request, waiting, chat, ended, not available; on a phone and a laptop. Skipped in the normal run:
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
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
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

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews/support-chat';
  final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
  const shot = ValueKey('screenshotRoot');
  Finder k(String key) => find.byKey(ValueKey(key));

  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await _loadFonts();
  });

  for (final (name, size) in [('phone', const Size(390, 800)), ('tablet', const Size(820, 1100)), ('laptop', const Size(1280, 800))]) {
    testWidgets('الدعم الفني: $name', (t) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final b = FakeBackend(signedInAs: Role.owner)..supportSessions.acceptAfter = null;

      final theme = buildTheme(shop.colors);
      var n = 0;
      Future<void> save(String what) async {
        await _settle(t);
        final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(shot));
        await t.runAsync(() async {
          final ui.Image image = await boundary.toImage(pixelRatio: 2);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$out/${name}_${++n}_$what.png').writeAsBytesSync(png!.buffer.asUint8List());
          image.dispose();
        });
      }

      /// The next looks of the page at the server.
      Future<void> look([int seconds = 7]) async {
        await t.pump(Duration(seconds: seconds));
        await _settle(t);
      }

      Future<void> openRow() async {
        if (find.byIcon(Icons.chat_bubble_outline).evaluate().isEmpty) {
          await t.tap(k('groupHeader_team'));
          await _settle(t);
        }
        await t.ensureVisible(find.byIcon(Icons.chat_bubble_outline));
        await _settle(t);
      }

      await t.pumpWidget(
        RepaintBoundary(
          key: shot,
          child: ProviderScope(
            overrides: [
              shopConfigProvider.overrideWithValue(shop),
              lockStoreProvider.overrideWithValue(InMemoryLockStore()),
              biometricProvider.overrideWithValue(_NoBiometric()),
              appVersionProvider.overrideWithValue('1.3.30'),
              updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
              dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            ],
            // No logo shimmer: a still frame.
            child: MediaQuery(
              data: MediaQueryData(size: size, disableAnimations: true),
              child: MaterialApp.router(
                debugShowCheckedModeBanner: false,
                // Text without a family is the phone's own font; the bundled one stands in.
                theme: theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: AppFonts.body)),
                locale: const Locale('ar'),
                supportedLocales: const [Locale('ar')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: DefaultTextStyle.merge(style: const TextStyle(fontFamily: AppFonts.body), child: child!)),
                routerConfig: buildRouter(auth: b.auth),
              ),
            ),
          ),
        ),
      );
      await _settle(t);
      await t.tap(find.text('الإعدادات').last);
      await _settle(t);
      await openRow();
      await t.tap(find.byIcon(Icons.chat_bubble_outline));
      await _settle(t);
      await save('request');

      await t.enterText(k('supSubject'), 'سعر عيار 21 لا يتحدّث');
      await t.tap(k('supRequest'));
      await _settle(t);
      await save('waiting');

      // Accepted while he is elsewhere: the row, the dot and the account sheet.
      await t.tap(find.byIcon(Icons.chevron_left).hitTestable().first);
      await _settle(t);
      b.supportSessions.accept();
      await look(21);
      await openRow();
      await save('accepted_row');
      await t.tap(find.byIcon(Icons.home_outlined).last);
      await _settle(t);
      await save('accepted_dot');
      await t.tap(find.byType(AccountChip).hitTestable().first);
      await _settle(t);
      await save('accepted_sheet');
      final messages = b.supportChat.messages;
      final at = b.clock.now();
      messages.add(SupportMessage(id: 'd0', body: 'أهلاً وسهلاً، معك الدعم الفني. كيف أساعدك؟', fromDeveloper: true, at: at));
      await t.tap(k('supportAccepted'));
      await look();
      await t.enterText(k('supText'), 'السلام عليكم، سعر عيار 21 متوقف منذ الصباح');
      await t.pump();
      await t.tap(k('supSend'));
      await _settle(t);
      messages.removeLast();
      final picture = File('shops/dar_dahab/app_icon.png').readAsBytesSync();
      messages.addAll([
        SupportMessage(id: 'p', body: '', fromDeveloper: false, at: at, readAt: at, media: SupportMedia.image(picture)),
        SupportMessage(id: 'v', body: '', fromDeveloper: false, at: at, readAt: at, media: SupportMedia.voice(Uint8List(4), const Duration(seconds: 9), wave: '3a5fc279b13d6e8f4a2c97b5e1486da3')),
        SupportMessage(id: 'd1', body: 'وصلت، أراجع مصدر السعر الآن وأعود إليك خلال دقائق', fromDeveloper: true, at: at, replyTo: messages[1].id),
      ]);
      await t.runAsync(() => precacheImage(MemoryImage(picture), t.element(k('supText'))));
      await look();
      await save('chat');
      await t.tap(k('supMic'));
      await t.pump(const Duration(seconds: 1));
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 90));
      }
      await save('recording');
      await t.tap(k('supDiscard'));
      await _settle(t);

      b.supportSessions.end();
      await look(5);
      await save('ended');
      await t.tap(k('supDone'));
      await _settle(t);
      await t.tap(k('supRequest'));
      await _settle(t);
      b.supportSessions.expire();
      await look(5);
      await save('unavailable');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 7));
    });
  }
}
