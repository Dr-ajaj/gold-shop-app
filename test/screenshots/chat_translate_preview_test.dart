/// Pictures of the chat translation: the one-time download, a cut one, and a
/// translated conversation, on a phone and a tablet. Skipped normally:
///
///   PREVIEW_DIR=… flutter test --run-skipped --tags screenshots test/screenshots/chat_translate_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/fake/fake_backend.dart' show FakeVoiceRecorder;
import 'package:gold_shop_app/features/chat/chat_pages.dart';
import 'package:gold_shop_app/features/chat/chat_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart' show loadFonts;

class _Words implements Translator {
  _Words(this.state);
  final TranslationState state;
  final go = Completer<void>();
  bool cut = false;
  @override
  Future<int> missing(List<String> texts, String to) async => state == TranslationState.done && go.isCompleted ? 0 : 50 * 1024 * 1024;
  @override
  Future<void> download(List<String> texts, String to, void Function(int got) got) async {
    got(21 * 1024 * 1024);
    if (cut) throw DataException('translate_network', tr('انقطع الاتصال. ما تم تحميله محفوظ، وتكمل إعادة المحاولة من حيث توقف.'));
    await go.future;
  }

  @override
  void cancelDownload() {}
  @override
  Future<List<Translated>> translate(List<String> texts, String to) async => [for (final t in texts) Translated(state == TranslationState.done ? 'Is this model still available?' : t, state)];
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  const shot = ValueKey('shot');
  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await loadFonts();
  });

  for (final (name, size) in [('phone', const Size(412, 850)), ('tablet', const Size(820, 1180)), ('wide', const Size(1180, 820))]) {
    testWidgets(name, (t) async {
      final shop = ShopConfig.fromJson('al_joud', (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
      HomeShop.saudi = Terms.saudi = true;
      addTearDown(() => HomeShop.saudi = Terms.saudi = false);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final base = buildTheme(shop.colors), font = base.textTheme;
      final theme = base.copyWith(textTheme: font.copyWith(bodyMedium: font.bodyMedium!.copyWith(fontFamily: AppFonts.body), bodySmall: font.bodySmall!.copyWith(fontFamily: AppFonts.body)));

      Future<void> show(_Words w, String what) async {
        final f = FakeBackend(signedInAs: Role.owner, showcase: true);
        f.chat!.replyAfter = null;
        await t.pumpWidget(
          RepaintBoundary(
            key: shot,
            child: ProviderScope(
              key: UniqueKey(),
              overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f)), chatRecorderProvider.overrideWithValue(FakeVoiceRecorder(f)), translatorProvider.overrideWithValue(w)],
              child: MaterialApp(debugShowCheckedModeBanner: false, theme: theme, builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!), home: const ChatPage('m1')),
            ),
          ),
        );
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 60));
        }
        await t.tap(find.byKey(const ValueKey('chatTranslate')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('lang_en')));
        await t.pumpAndSettle();
        await t.runAsync(() async {
          final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(shot)).toImage(pixelRatio: 1);
          File('$out/mt_${name}_$what.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
        });
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 7));
      }

      await show(_Words(TranslationState.done), 'download');
      await show(_Words(TranslationState.done)..cut = true, 'cut');
      await show(_Words(TranslationState.done)..go.complete(), 'done');
    });
  }
}
