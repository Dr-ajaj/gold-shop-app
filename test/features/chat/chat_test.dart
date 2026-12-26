import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/fake/fake_backend.dart' show FakeVoiceRecorder;
import 'package:gold_shop_app/features/chat/chat_pages.dart';
import 'package:gold_shop_app/features/chat/chat_providers.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart' show VoiceBar;
import 'package:material_ui/material_ui.dart';

class _Clock implements AppClock {
  DateTime at = DateTime(2026, 11, 5, 12);
  @override
  DateTime now() => at;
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
}
