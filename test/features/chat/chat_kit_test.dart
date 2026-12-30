import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/support_chat/mic_recorder.dart' show loudness;
import 'package:gold_shop_app/features/chat/chat_kit.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:material_ui/material_ui.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

void main() {
  final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
  Finder k(String key) => find.byKey(ValueKey(key));

  Future<FakeBackend> open(WidgetTester t, Widget page) async {
    final f = FakeBackend(signedInAs: Role.owner);
    f.supportSessions.accept(); // the chat opens inside a session
    f.supportChat.messages.add(SupportMessage(id: 'd', body: 'أهلاً وسهلاً', fromDeveloper: true, at: DateTime(2026, 12, 30, 10)));
    await t.pumpWidget(ProviderScope(
      overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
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
    final f = await open(t, const SupportChatPage());
    final words = find.text('أهلاً وسهلاً');
    await t.drag(words, const Offset(20, 0));
    await t.pumpAndSettle();
    expect(k('supReply'), findsNothing, reason: 'too short a pull');
    await t.drag(words, const Offset(-90, 0));
    await t.pumpAndSettle();
    expect(k('supReply'), findsNothing, reason: 'that way a page goes back');
    await t.drag(words, const Offset(90, 0));
    await t.pumpAndSettle();
    expect(k('supReply'), findsOneWidget);
    await t.tap(k('supReplyOff'));
    await t.pumpAndSettle();
    expect(k('supReply'), findsNothing);
    await t.tap(words);
    await t.pumpAndSettle();
    await t.tap(k('act_reply'));
    await t.pumpAndSettle();
    await t.enterText(k('supText'), 'شكراً');
    await t.pump();
    await t.tap(k('supSend'));
    await t.pumpAndSettle();
    expect(k('supReply'), findsNothing);
    final mine = f.supportChat.messages.firstWhere((m) => !m.fromDeveloper);
    expect((mine.body, mine.replyTo), ('شكراً', 'd'));
    expect(find.descendant(of: k('msg_${mine.id}'), matching: find.byType(QuoteBox)), findsOneWidget);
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
    await open(t, const SupportChatPage());
    await t.tap(k('supMic'));
    await t.pump();
    await t.pump();
    List<double> bars() => t.widget<WaveBars>(find.descendant(of: k('supWave'), matching: find.byType(WaveBars))).levels;
    expect(bars().every((x) => x == 0), isTrue);
    await t.pump(const Duration(milliseconds: 500));
    final a = bars();
    expect(a.last, greaterThan(0));
    await t.pump(const Duration(milliseconds: 500));
    expect(bars(), isNot(a));
    await t.tap(k('supSendVoice'));
    await t.pump();
    await t.pump();
    expect(t.widget<VoiceBar>(find.byType(VoiceBar)).media.wave, hasLength(waveBars));
    await done(t);
  });
}
