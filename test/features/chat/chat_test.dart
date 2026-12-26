import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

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

    await chat.send('m1', voice: const Duration(seconds: 7));
    var r = await rami();
    expect(r.typing, isTrue);
    expect(r.last!.summary, 'رسالة صوتية');
    expect(r.last!.seen, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    r = await rami();
    expect(r.typing, isFalse);
    expect(r.last!.mine, isFalse);
    await expectLater(chat.send('m1', voice: const Duration(minutes: 3)), throwsA(isA<DataException>()));
  });

  test('empty and forbidden messages are refused; real shops have no chat', () async {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    await expectLater(f.chat!.send('m1', text: '  '), throwsA(isA<DataException>()));
    await expectLater(f.chat!.send('m0', text: 'أنا'), throwsA(isA<DataException>()));
    expect(FakeBackend(signedInAs: Role.owner).chat, isNull);
  });
}
