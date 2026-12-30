// «الدعم الفني» as a session: idle → requested → active → ended, and
// unavailable → retry; cancel; a server without sessions keeps the open thread.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart' show SupportChatPage;
import 'package:gold_shop_app/features/support_chat/support_notice.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Finder k(String key) => find.byKey(ValueKey(key));
  final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

  Future<FakeBackend> open(WidgetTester t, {bool sessions = true}) async {
    final f = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.acceptAfter = null;
    await t.pumpWidget(ProviderScope(
      overrides: [
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        if (!sessions) supportSessionsProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        home: const Directionality(textDirection: TextDirection.rtl, child: SupportChatPage()),
      ),
    ));
    await t.pump();
    await t.pump();
    return f;
  }

  /// One look of the page at the server (every 4 seconds).
  Future<void> look(WidgetTester t) async {
    await t.pump(const Duration(seconds: 5));
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('idle → requested → active → ended → idle', (t) async {
    final f = await open(t);
    expect(k('supIdle'), findsOneWidget);
    expect(find.text('تواصل مع الدعم الفني'), findsOneWidget);
    expect(k('supText'), findsNothing, reason: 'no chat before a session');

    await t.enterText(k('supSubject'), 'السعر ما عم يتحدث');
    await t.tap(k('supRequest'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(k('supWaiting'), findsOneWidget);
    expect(find.textContaining('«السعر ما عم يتحدث»'), findsOneWidget);
    expect(f.supportSessions.current.status, SupportSessionStatus.pending);

    await look(t);
    expect(k('supWaiting'), findsOneWidget, reason: 'still waiting until accepted');

    f.supportSessions.accept();
    await look(t);
    expect(k('supWaiting'), findsNothing);
    expect(k('supText'), findsOneWidget, reason: 'the chat opens by itself');
    expect(k('supOpen'), findsOneWidget);

    await t.enterText(k('supText'), 'مرحبا');
    await t.pump();
    await t.tap(k('supSend'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('مرحبا'), findsOneWidget);

    f.supportSessions.end();
    await look(t);
    expect(k('supEnded'), findsOneWidget);
    expect(find.text('انتهت الجلسة، شكراً لك'), findsOneWidget);
    expect(await f.supportChat.thread(), isEmpty, reason: 'the conversation is gone');

    await t.tap(k('supDone'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(k('supIdle'), findsOneWidget);
  });

  testWidgets('nobody accepts → unavailable → retry asks again', (t) async {
    final f = await open(t);
    await t.tap(k('supRequest'));
    await t.pump();
    f.supportSessions.expire();
    await look(t);
    expect(k('supUnavailable'), findsOneWidget);
    expect(find.text('الدعم غير متاح الآن'), findsOneWidget);
    await t.tap(k('supRetry'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(k('supWaiting'), findsOneWidget);
    expect(f.supportSessions.current.status, SupportSessionStatus.pending);
  });

  testWidgets('a waiting request can be taken back', (t) async {
    final f = await open(t);
    await t.tap(k('supRequest'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(k('supCancel'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(k('supIdle'), findsOneWidget);
    expect(f.supportSessions.current.status, SupportSessionStatus.none);
  });

  testWidgets('the developer opens a session himself: the chat shows at once', (t) async {
    final f = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.accept();
    await t.pumpWidget(ProviderScope(
      overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
      child: MaterialApp(theme: buildTheme(shop.colors), home: const Directionality(textDirection: TextDirection.rtl, child: SupportChatPage())),
    ));
    await t.pump();
    await t.pump();
    expect(k('supText'), findsOneWidget);
  });

  testWidgets('a server without sessions: the open thread as before', (t) async {
    await open(t, sessions: false);
    expect(k('supIdle'), findsNothing);
    expect(k('supText'), findsOneWidget);
  });

  group('«تم قبول طلبك، تفضل إلى المحادثة»', () {
    Future<void> chip(WidgetTester t, FakeBackend f) async {
      await t.pumpWidget(ProviderScope(
        overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
        child: MaterialApp(theme: buildTheme(shop.colors), home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: AccountChip())))),
      ));
      await t.pump();
      await t.pump();
    }

    Badge dot(WidgetTester t) => t.widget<Badge>(k('supportDot'));

    testWidgets('accepted while away: a dot on the account chip and a row in its sheet; opening the chat clears it', (t) async {
      final f = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.acceptAfter = null;
      await f.supportSessions.request('السعر');
      await chip(t, f);
      expect(dot(t).isLabelVisible, isFalse, reason: 'still waiting');
      f.supportSessions.accept();
      await t.pump(SupportWatch.waiting);
      await t.pump(const Duration(milliseconds: 50));
      expect(dot(t).isLabelVisible, isTrue);
      await t.tap(find.byType(AccountChip));
      await t.pumpAndSettle();
      expect(find.text(supportAcceptedText), findsOneWidget);
      await t.tap(k('supportAccepted'));
      for (var i = 0; i < 3; i++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(SupportChatPage), findsOneWidget);
      Navigator.of(t.element(find.byType(SupportChatPage))).pop();
      await t.pumpAndSettle();
      expect(dot(t).isLabelVisible, isFalse);
    });

    testWidgets('nothing asked, or an employee: no dot, no timer', (t) async {
      for (final role in [Role.owner, Role.sales]) {
        await chip(t, FakeBackend(signedInAs: role, seed: false));
        expect(dot(t).isLabelVisible, isFalse);
        final c = ProviderScope.containerOf(t.element(find.byType(AccountChip)));
        expect(c.read(supportWatchProvider)?.status, role == Role.owner ? SupportSessionStatus.none : null);
        await t.pumpWidget(const SizedBox());
      }
    });
  });

  test('the server words', () {
    expect(SupportSession.fromJson({'on': true, 'status': 'expired'}).status, SupportSessionStatus.unavailable);
    expect(SupportSession.fromJson({'on': false, 'status': 'none'}).on, isFalse);
    expect(SupportSession.fromJson({'status': 'active', 'id': 'x', 'wait_minutes': 30}).status, SupportSessionStatus.active);
  });
}
