import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/fake/fake_backend.dart' show FakeVoiceRecorder;
import 'package:gold_shop_app/features/chat/chat_kit.dart';
import 'package:gold_shop_app/features/chat/chat_pages.dart';
import 'package:gold_shop_app/features/chat/chat_providers.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart' show piecePhotoPickerProvider;
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart' show SupportChatPage;
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';

class _Clock implements AppClock {
  DateTime at = DateTime(2026, 11, 5, 12);
  @override
  DateTime now() => at;
}

class _OnePicture extends ImagePickerPlatform {
  _OnePicture(this.bytes);
  final Uint8List bytes;
  @override
  Future<XFile?> getImageFromSource({required ImageSource source, ImagePickerOptions options = const ImagePickerOptions()}) async => XFile.fromData(bytes);
}

void main() {
  test('who may write to whom', () {
    bool can(Role a, Role b, [bool same = true]) => canChat(a, b, sameBranch: same);
    expect(can(Role.owner, Role.sales, false), isTrue);
    expect(can(Role.sales, Role.owner, false), isTrue);
    expect(can(Role.manager, Role.sales), isTrue);
    expect(can(Role.sales, Role.manager), isTrue);
    expect(can(Role.manager, Role.sales, false), isFalse);
    expect(can(Role.sales, Role.viewer), isFalse);
    expect(can(Role.sales, Role.sales), isFalse);
    expect(can(Role.manager, Role.manager), isFalse);
  });

  test('a conversation goes whole 24 hours after its last message', () async {
    final clock = _Clock();
    final f = FakeBackend(clock: clock, signedInAs: Role.owner, showcase: true);
    final chat = f.chat!..replyAfter = null;
    Future<ChatContact> rami() async => (await chat.watch().first).firstWhere((c) => c.id == 'm1');

    expect((await rami()).unread, 1);
    await chat.markRead('m1');
    expect((await rami()).unread, 0);

    clock.at = clock.at.add(const Duration(hours: 23));
    await chat.send('m1', text: 'نعم');
    clock.at = clock.at.add(const Duration(hours: 23));
    expect((await rami()).messages, hasLength(2), reason: 'the new message restarted the time');
    clock.at = clock.at.add(const Duration(hours: 1));
    expect((await rami()).messages, isEmpty);
    expect((await rami()).closesAt, isNull);
  });

  test('a voice message, then the other side writes and answers', () async {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    final chat = f.chat!..replyAfter = const Duration(milliseconds: 20);
    Future<ChatContact> rami() async => (await chat.watch().first).firstWhere((c) => c.id == 'm1');

    await chat.send('m1', voice: SupportMedia.voice(Uint8List(4), const Duration(seconds: 7)));
    var r = await rami();
    expect(r.typing, isTrue);
    expect(r.last!.summary, 'رسالة صوتية');
    expect(r.last!.seen, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    r = await rami();
    expect(r.typing, isFalse);
    expect(r.last!.mine, isFalse);
  });

  test('empty and forbidden messages are refused; real shops have no chat', () async {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    await expectLater(f.chat!.send('m1', text: '  '), throwsA(isA<DataException>()));
    await expectLater(f.chat!.send('m0', text: 'أنا'), throwsA(isA<DataException>()));
    expect(FakeBackend(signedInAs: Role.owner).chat, isNull);
  });

  test('the server answer: device clock, unread, files still to come', () {
    Map<String, Object?> m(String id, bool mine, bool read, [String? kind]) =>
        {'id': id, 'mine': mine, 'body': kind == null ? 'نص' : '', 'kind': kind, 'seconds': 7, 'at': '2026-11-05T09:00:00Z', 'read': read};
    final r = {
      'now': '2026-11-05T10:00:00Z',
      'people': [
        {'id': 'p', 'name': 'rami', 'role': 'sales', 'typing': true, 'messages': [m('1', true, true), m('2', false, false), m('3', false, false, 'voice')]},
      ],
    };
    final now = DateTime(2026, 11, 5, 20);
    var p = parseChatState(r, now: now).single;
    expect(p.typing, isTrue);
    expect(p.unread, 2);
    expect(p.closesAt!.difference(now), const Duration(hours: 23));
    expect(p.last!.loading, isTrue);
    expect(p.last!.summary, 'رسالة صوتية');
    p = parseChatState(r, now: now, files: {'3': SupportMedia.voice(Uint8List(4), const Duration(seconds: 7))}).single;
    expect(p.last!.loading, isFalse);
    expect(p.last!.voice, isNotNull);
  });

  testWidgets('the microphone sends a recording, or drops it', (t) async {
    final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    f.chat!.replyAfter = const Duration(seconds: 4);
    await t.pumpWidget(ProviderScope(
      overrides: [
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        chatRecorderProvider.overrideWithValue(FakeVoiceRecorder(f)),
      ],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        home: const Directionality(textDirection: TextDirection.rtl, child: ChatPage('m1')),
      ),
    ));
    await t.pump();
    await t.pump();
    Future<void> tap(String key) async {
      await t.tap(find.byKey(ValueKey(key)));
      await t.pump();
      await t.pump();
    }

    await tap('chatMic');
    await t.pump(const Duration(seconds: 2));
    expect(find.text('0:02'), findsOneWidget);
    await tap('chatDiscard');
    expect(find.byType(VoiceBar), findsNothing);

    await tap('chatMic');
    await tap('chatSendVoice');
    expect(find.byType(VoiceBar), findsOneWidget);
    expect(find.text('يكتب الآن…'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.text('يكتب الآن…'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  // As in WhatsApp (2026-12-26): a picture waits with its words, and the
  // microphone never goes away.
  for (final support in [false, true]) {
    testWidgets('picture, words and a recording together (${support ? 'support' : 'staff'})', (t) async {
      final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      ImagePickerPlatform.instance = _OnePicture(png);
      final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
      final f = FakeBackend(signedInAs: Role.owner, showcase: true);
      f.chat!.replyAfter = null;
      f.supportSessions.accept(); // v201: the chat opens inside a session
      await t.pumpWidget(ProviderScope(
        overrides: [
          dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
          chatRecorderProvider.overrideWithValue(FakeVoiceRecorder(f)),
          piecePhotoPickerProvider.overrideWithValue(({required camera}) async => png),
        ],
        child: MaterialApp(
          theme: buildTheme(shop.colors),
          home: Directionality(textDirection: TextDirection.rtl, child: support ? const SupportChatPage() : const ChatPage('m1')),
        ),
      ));
      await t.pumpAndSettle();
      Future<void> tap(Finder x) async {
        await t.tap(x);
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump();
        await t.pump();
      }

      Finder k(String key) => find.byKey(ValueKey(key));
      Future<List<SupportMessage>> thread() async => (await t.runAsync(() => f.supportChat.thread()))!;
      Future<List<ChatMessage>> staff() async => (await t.runAsync(() => f.chat!.watch().first))!.firstWhere((c) => c.id == 'm1').messages;
      final before = support ? (await thread()).length : (await staff()).length;
      await tap(support ? k('supPhoto') : find.byTooltip('صورة'));
      if (!support) {
        await t.pumpAndSettle();
        await tap(find.text('المعرض'));
        await t.pumpAndSettle();
      }
      expect(k(support ? 'supPending' : 'chatPending'), findsOneWidget);
      expect(k(support ? 'supMicBeside' : 'chatMicBeside'), findsOneWidget);
      await t.enterText(k(support ? 'supText' : 'chatText'), 'هذه القطعة');
      await t.pump();
      expect(k(support ? 'supMicBeside' : 'chatMicBeside'), findsOneWidget);
      await tap(k(support ? 'supMicBeside' : 'chatMicBeside'));
      expect(k(support ? 'supPending' : 'chatPending'), findsOneWidget, reason: 'still seen while recording');
      await t.pump(const Duration(seconds: 2));
      await tap(k(support ? 'supSendVoice' : 'chatSendVoice'));
      await t.pump(const Duration(milliseconds: 100));
      if (support) {
        final m = (await thread()).skip(before).where((x) => !x.fromDeveloper).toList();
        expect(m.map((x) => (x.media?.kind, x.body)), [(SupportMediaKind.image, 'هذه القطعة'), (SupportMediaKind.voice, '')]);
      } else {
        final m = (await staff()).skip(before).toList();
        expect(m.map((x) => (x.photo != null, x.voice != null, x.text)), [(true, false, 'هذه القطعة'), (false, true, '')]);
      }
      expect(k(support ? 'supPending' : 'chatPending'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }

  for (final size in const [Size(1366, 800), Size(1180, 820), Size(915, 412)]) {
    testWidgets('wide $size: the list stays beside the conversation', (t) async {
      HomeShop.saudi = Terms.saudi = true;
      addTearDown(() => HomeShop.saudi = Terms.saudi = false);
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final shop = ShopConfig.fromJson('saudi_base', (jsonDecode(File('saudi/saudi_base/shop.json').readAsStringSync()) as Map).cast<String, Object?>(), dir: 'saudi/saudi_base');
      final f = FakeBackend(signedInAs: Role.owner, showcase: true);
      f.chat!.replyAfter = null;
      await t.pumpWidget(ProviderScope(
        overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f)), chatRecorderProvider.overrideWithValue(FakeVoiceRecorder(f))],
        child: MaterialApp(
          theme: buildTheme(shop.colors),
          builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          home: const ChatListPage(),
        ),
      ));
      await t.pumpAndSettle();
      final rows = [for (final e in find.byType(ListTile).evaluate()) e.widget.key!];
      await t.tap(find.byKey(const ValueKey('chat_m1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat_m1')), findsOneWidget);
      expect(find.byType(BackButton), findsNothing);
      await t.enterText(find.byKey(const ValueKey('chatText')), 'مرحباً');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is ChatBubble && w.m.text == 'مرحباً'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('chatText')), 'لم تُرسل');
      await t.tap(find.byKey(rows.firstWhere((k) => k != const ValueKey('chat_m1'))));
      await t.pumpAndSettle();
      expect(find.byWidgetPredicate((w) => w is ChatBubble && w.m.text == 'مرحباً'), findsNothing);
      expect(find.text('لم تُرسل'), findsNothing, reason: 'words written to one person never go to another');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}
