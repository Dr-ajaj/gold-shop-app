/// Pictures of the chats in the Saudi app, made-up people. Skipped normally:
///
///   PREVIEW_DIR=… flutter test --run-skipped --tags screenshots test/screenshots/chats_preview_test.dart
@Tags(['screenshots'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:material_ui/material_ui.dart';

import '../features/saudi/app_harness.dart' show loadFonts;

class _Support implements SupportChatService {
  _Support(this.recorder, this.messages);
  final List<SupportMessage> messages;
  @override
  final VoiceRecorder recorder;
  @override
  bool get replies => true;
  @override
  Future<List<SupportMessage>> thread() async => messages;
  @override
  Future<SupportPeek?> peek() async => SupportPeek(last: messages.last, unread: 1);
  @override
  Future<void> send(String body, {SupportMedia? media, String? replyTo}) async {}
}

void main() {
  final out = Platform.environment['PREVIEW_DIR'] ?? '/home/claude/previews';
  const shot = ValueKey('shot');
  setUpAll(() async {
    Directory(out).createSync(recursive: true);
    await loadFonts();
  });

  testWidgets('chats', (t) async {
    final shop = ShopConfig.fromJson('saudi_base', (jsonDecode(File('saudi/saudi_base/shop.json').readAsStringSync()) as Map).cast<String, Object?>(), dir: 'saudi/saudi_base');
    HomeShop.saudi = Terms.saudi = true;
    addTearDown(() => HomeShop.saudi = Terms.saudi = false);
    t.view.physicalSize = const Size(824, 1700);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    // Body text has no family in the theme (the phone's own font): Plex stands in for it here.
    final base = buildTheme(shop.colors), font = base.textTheme;
    final theme = base.copyWith(
      textTheme: font.copyWith(
        bodyMedium: font.bodyMedium!.copyWith(fontFamily: AppFonts.body),
        bodySmall: font.bodySmall!.copyWith(fontFamily: AppFonts.body),
      ),
    );
    final photo = File('assets/sample_pieces/bangle.jpg').readAsBytesSync();

    Future<void> snap(String name) async {
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate().toList()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(() async {
        final img = await t.renderObject<RenderRepaintBoundary>(find.byKey(shot)).toImage(pixelRatio: 2);
        File('$out/$name.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }

    Future<FakeBackend> show(Widget page, {Role role = Role.owner, List<SupportMessage>? support}) async {
      final f = FakeBackend(signedInAs: role, showcase: true);
      f.chat!.replyAfter = null;
      f.supportSessions.accept();
      await t.pumpWidget(
        RepaintBoundary(
          key: shot,
          child: ProviderScope(
            key: UniqueKey(),
            overrides: [
              dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
              chatRecorderProvider.overrideWithValue(FakeVoiceRecorder(f)),
              if (support != null) ...[supportChatProvider.overrideWithValue(_Support(FakeVoiceRecorder(f), support)), featureOpenProvider(Features.supportStaff).overrideWithValue(true)],
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
              home: page,
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 60));
      }
      return f;
    }

    final f = await show(const ChatPage('m1'));
    Future<List<ChatMessage>> all() async => (await t.runAsync(() => f.chat!.watch().first))!.firstWhere((c) => c.id == 'm1').messages;
    final asked = (await all()).last.id;
    await t.runAsync(() => f.chat!.send('m1', text: 'نعم، هذا الموديل متوفر', photo: photo, replyTo: asked));
    await t.runAsync(() => f.chat!.send('m1', voice: SupportMedia.voice(Uint8List(4), const Duration(seconds: 9), wave: '3a5fc279b13d6e8f4a2c97b5e1486da3')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('msg_$asked')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('act_reply')));
    await t.pumpAndSettle();
    await snap('app_1chat');
    await t.tap(find.byKey(const ValueKey('chatMic')));
    await t.pump();
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await snap('app_2record');
    await t.tap(find.byKey(const ValueKey('chatDiscard')));
    await t.pumpAndSettle();
    await t.tap(find.byType(Image).first);
    await t.pumpAndSettle();
    await snap('app_3photo');

    // A laptop, an iPad and a phone held sideways: the list beside the conversation.
    for (final (name, size) in [('app_6laptop', const Size(1366, 800)), ('app_7ipad', const Size(1180, 820)), ('app_8land', const Size(915, 412))]) {
      t.view.physicalSize = size * 2;
      final f = await show(const ChatListPage());
      final asked = (await t.runAsync(() => f.chat!.watch().first))!.firstWhere((c) => c.id == 'm1').messages.last.id;
      await t.runAsync(() => f.chat!.send('m1', text: 'نعم، هذا الموديل متوفر', photo: photo, replyTo: asked));
      await t.runAsync(() => f.chat!.send('m1', voice: SupportMedia.voice(Uint8List(4), const Duration(seconds: 9), wave: '3a5fc279b13d6e8f4a2c97b5e1486da3')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('chat_m1')));
      await t.pumpAndSettle();
      await snap(name);
    }
    t.view.physicalSize = const Size(824, 1700);

    final at = DateTime(2026, 12, 26, 16);
    final support = [
      SupportMessage(id: '1', body: 'مرحباً، كيف يمكنني مساعدتك؟', fromDeveloper: true, at: at),
      SupportMessage(id: '2', body: 'صورة الخاتم لا تظهر في التطبيق', fromDeveloper: false, at: at.add(const Duration(minutes: 3)), readAt: at, media: SupportMedia.image(photo)),
      SupportMessage(id: '3', body: 'أرسل لي رقم القطعة من فضلك', fromDeveloper: true, at: at.add(const Duration(minutes: 5)), replyTo: '2'),
    ];
    await show(const ChatListPage(), role: Role.sales, support: support);
    await snap('app_4list');
    await show(const SupportChatPage(), role: Role.sales, support: support);
    await snap('app_5support');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 7));
  });
}
