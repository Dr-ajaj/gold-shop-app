import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/fake/fake_backend.dart' show FakeVoiceRecorder;
import 'package:gold_shop_app/data/support_chat/mic_recorder.dart' show loudness;
import 'package:gold_shop_app/features/chat/chat_kit.dart';
import 'package:gold_shop_app/features/chat/chat_pages.dart';
import 'package:gold_shop_app/features/chat/chat_providers.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:material_ui/material_ui.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

class _Words implements Translator {
  final asked = <List<String>>[];
  String? fails;
  @override
  Future<List<String>> translate(List<String> texts, String to) async {
    if (fails != null) throw DataException('translate', fails!);
    asked.add(texts);
    return [for (final t in texts) '$to: $t'];
  }
}

/// The employee's side of a conversation the developer started.
class _Support implements SupportChatService {
  _Support(this.b);
  final FakeBackend b;
  final messages = [
    SupportMessage(id: 'a', body: 'مرحبا', fromDeveloper: true, at: DateTime(2026, 12, 26, 10)),
  ];
  @override
  bool get replies => true;
  @override
  late final recorder = FakeVoiceRecorder(b);
  @override
  Future<List<SupportMessage>> thread() async => [...messages];
  @override
  Future<SupportPeek?> peek() async => SupportPeek(last: messages.last, unread: 1);
  @override
  Future<void> send(String body, {SupportMedia? media, String? replyTo}) async =>
      messages.add(SupportMessage(id: 'n${messages.length}', body: body, fromDeveloper: false, at: DateTime(2026, 12, 26, 11), media: media, replyTo: replyTo));
}

void main() {
  final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
  Finder k(String key) => find.byKey(ValueKey(key));

  Future<FakeBackend> open(WidgetTester t, Widget page, {Translator? words, SupportChatService Function(FakeBackend)? support, Role role = Role.owner}) async {
    final f = FakeBackend(signedInAs: role, showcase: true);
    f.chat!.replyAfter = null;
    f.supportSessions.accept(); // v201: the chat opens inside a session
    await t.pumpWidget(ProviderScope(
      overrides: [
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        chatRecorderProvider.overrideWithValue(FakeVoiceRecorder(f)),
        translatorProvider.overrideWithValue(words),
        if (support != null) ...[
          supportChatProvider.overrideWithValue(support(f)),
          featureOpenProvider(Features.supportStaff).overrideWithValue(true),
        ],
      ],
      child: MaterialApp(theme: buildTheme(shop.colors), home: Directionality(textDirection: TextDirection.rtl, child: page)),
    ));
    await t.pump();
    await t.pump();
    return f;
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 7));
  }

  test('the shape of a sound', () {
    expect(waveOf(const []), '');
    expect(waveOf(const [0, .5, 1]), '08f');
    final long = waveOf([for (var i = 0; i < 1000; i++) i / 1000]);
    expect(long, hasLength(waveBars));
    expect(RegExp(r'^[0-9a-f]{1,64}$').hasMatch(long), isTrue, reason: 'what the server takes');
    expect(long.codeUnitAt(0) < long.codeUnitAt(waveBars - 1), isTrue);
    expect(WaveBars.of(SupportMedia.voice(Uint8List(0), Duration.zero, wave: '0f')), [0, 1]);
    expect(WaveBars.of(SupportMedia.voice(Uint8List(0), Duration.zero)), isNotEmpty);
    expect([loudness(-160), loudness(double.negativeInfinity), loudness(0)], [0, 0, 1]);
    expect(loudness(-20) > loudness(-35), isTrue);
  });

  testWidgets('pulling a message aside answers it; ✕ drops the answer', (t) async {
    final f = await open(t, const ChatPage('m1'));
    final first = (await t.runAsync(() => f.chat!.watch().first))!.firstWhere((c) => c.id == 'm1').messages.last;
    final words = find.text(first.text);
    await t.drag(words, const Offset(20, 0));
    await t.pumpAndSettle();
    expect(k('chatReply'), findsNothing, reason: 'too short a pull');
    await t.drag(words, const Offset(-90, 0));
    await t.pumpAndSettle();
    expect(k('chatReply'), findsNothing, reason: 'that way a page goes back');
    await t.drag(words, const Offset(90, 0));
    await t.pumpAndSettle();
    expect(k('chatReply'), findsOneWidget);
    await t.tap(k('chatReplyOff'));
    await t.pumpAndSettle();
    expect(k('chatReply'), findsNothing);
    await t.tap(words);
    await t.pumpAndSettle();
    await t.tap(k('act_reply'));
    await t.pumpAndSettle();
    await t.enterText(k('chatText'), 'نعم متوفر');
    await t.pump();
    await t.tap(k('chatSend'));
    await t.pumpAndSettle();
    expect(k('chatReply'), findsNothing);
    final last = (await t.runAsync(() => f.chat!.watch().first))!.firstWhere((c) => c.id == 'm1').messages.last;
    expect((last.text, last.replyTo), ('نعم متوفر', first.id));
    expect(find.descendant(of: k('msg_${last.id}'), matching: find.byType(QuoteBox)), findsOneWidget);
    await done(t);
  });

  testWidgets('a picture opens over the whole screen and closes', (t) async {
    final f = await open(t, const SupportChatPage());
    await t.runAsync(() => f.supportChat.send('', media: SupportMedia.image(_png)));
    await t.pump(const Duration(seconds: 6));
    await t.pump();
    final id = f.supportChat.messages.firstWhere((m) => m.media != null).id;
    await t.tap(k('photo_$id'));
    await t.pumpAndSettle();
    expect(k('photoPage'), findsOneWidget);
    await t.tap(k('photoClose'));
    await t.pumpAndSettle();
    expect(k('photoPage'), findsNothing);
    await t.tap(k('photo_$id'));
    await t.pumpAndSettle();
    await t.drag(k('photoPage'), const Offset(0, 300));
    await t.pumpAndSettle();
    expect(k('photoPage'), findsNothing, reason: 'pulled down');
    await done(t);
  });

  testWidgets('the bars move with the sound while recording', (t) async {
    await open(t, const ChatPage('m1'));
    await t.tap(k('chatMic'));
    await t.pump();
    await t.pump();
    List<double> bars() => t.widget<WaveBars>(find.descendant(of: k('chatWave'), matching: find.byType(WaveBars))).levels;
    expect(bars().every((x) => x == 0), isTrue);
    await t.pump(const Duration(milliseconds: 500));
    final a = bars();
    expect(a.last, greaterThan(0));
    await t.pump(const Duration(milliseconds: 500));
    expect(bars(), isNot(a));
    await t.tap(k('chatSendVoice'));
    await t.pump();
    await t.pump();
    expect(t.widget<VoiceBar>(find.byType(VoiceBar)).media.wave, hasLength(waveBars));
    await done(t);
  });

  testWidgets('no translation account: no button', (t) async {
    await open(t, const ChatPage('m1'));
    expect(k('chatTranslate'), findsNothing);
    await done(t);
  });

  testWidgets('only the other side is translated, once, and the original stays near', (t) async {
    final words = _Words();
    final f = await open(t, const ChatPage('m1'), words: words);
    await t.runAsync(() => f.chat!.send('m1', text: 'كلامي'));
    await t.pump();
    final theirs = (await t.runAsync(() => f.chat!.watch().first))!.firstWhere((c) => c.id == 'm1').messages.firstWhere((m) => !m.mine);
    await t.tap(k('chatTranslate'));
    await t.pumpAndSettle();
    await t.tap(k('lang_fil'));
    await t.pumpAndSettle();
    expect(words.asked, [
      [theirs.text],
    ]);
    expect(find.text('fil: ${theirs.text}'), findsOneWidget);
    expect(find.text('كلامي'), findsOneWidget);
    expect(find.text('Filipino'), findsOneWidget);
    await t.tap(k('original_${theirs.id}'));
    await t.pumpAndSettle();
    expect(find.text(theirs.text), findsOneWidget);
    await t.runAsync(() => f.chat!.send('m1', text: 'ثانية'));
    await t.pumpAndSettle();
    expect(words.asked, hasLength(1), reason: 'nothing is asked twice');
    await t.tap(k('chatTranslate'));
    await t.pumpAndSettle();
    await t.ensureVisible(k('langOff'));
    await t.tap(k('langOff'));
    await t.pumpAndSettle();
    expect(find.text('ترجمة'), findsOneWidget);
    await done(t);
  });

  test('a long conversation is translated whole, in parts the translator takes', () async {
    final words = _Words(), t = ChatTranslation(words);
    final items = [for (var i = 0; i < 70; i++) ChatItem(id: '$i', mine: i.isOdd, time: '', text: i < 40 ? 'x' * 2000 : 'k$i')];
    t.choose('en');
    for (var i = 0; i < 9; i++) {
      await t.fill(items);
    }
    expect(words.asked.expand((x) => x), hasLength(35));
    expect(words.asked.map((x) => x.join().length), everyElement(lessThanOrEqualTo(20000)));
    expect(words.asked.first.first, 'k68', reason: 'the newest first');
    expect(t.has('0'), isTrue);
  });

  testWidgets('a translation that fails says why and leaves the words', (t) async {
    final words = _Words()..fails = 'انتهى رصيد الترجمة لهذا الشهر';
    await open(t, const ChatPage('m1'), words: words);
    await t.tap(k('chatTranslate'));
    await t.pumpAndSettle();
    await t.tap(k('lang_en'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('انتهى رصيد الترجمة لهذا الشهر'), findsOneWidget);
    expect(find.text('ترجمة'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await done(t);
  });

  testWidgets('an employee sees «الدعم الفني» first and answers there', (t) async {
    late _Support s;
    await open(t, const ChatListPage(), role: Role.sales, support: (b) => s = _Support(b));
    await t.pump();
    expect(find.text('الدعم الفني'), findsOneWidget);
    expect(find.text('مرحبا'), findsOneWidget);
    await t.tap(k('chat_support'));
    await t.pumpAndSettle();
    await t.enterText(k('supText'), 'أهلاً');
    await t.pump();
    await t.tap(k('supSend'));
    await t.pumpAndSettle();
    expect(s.messages.last.body, 'أهلاً');
    expect(find.text('أهلاً'), findsOneWidget);
    await done(t);
  });

  testWidgets('the owner keeps the support in the settings only', (t) async {
    await open(t, const ChatListPage(), support: _Support.new);
    await t.pump();
    expect(k('chat_support'), findsNothing);
    await done(t);
  });
}
