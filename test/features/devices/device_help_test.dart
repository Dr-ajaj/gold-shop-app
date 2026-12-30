// «اطلب الموافقة من الدعم» on «جهاز جديد بانتظار الموافقة» (Saudi base, v202):
// send with a note → «تم إرسال طلبك» and a 5-minute countdown → one more send;
// three a day; Dar Dahab has no button. And «تم قبول طلبك، تفضل إلى المحادثة»
// when the developer accepts a chat while the user is elsewhere.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/core/widgets/pill_button.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/support_chat/support_chat_page.dart';
import 'package:gold_shop_app/features/support_chat/support_notice.dart';
import 'package:material_ui/material_ui.dart';

class _Clock implements AppClock {
  DateTime t = DateTime(2026, 12, 30, 10);
  @override
  DateTime now() => t;
}

void main() {
  Finder k(String key) => find.byKey(ValueKey(key));
  // The look of the shop does not matter here (al_joud's logo is made by
  // shop_identity and not in the tree); HomeShop.saudi picks the base.
  final joud = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

  Future<FakeBackend> pump(WidgetTester t, Widget home, {bool saudi = true, FakeBackend? backend}) async {
    HomeShop.saudi = saudi;
    addTearDown(() => HomeShop.saudi = false);
    await t.binding.setSurfaceSize(const Size(430, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final f = backend ?? FakeBackend(signedInAs: Role.sales, clock: _Clock());
    await t.pumpWidget(ProviderScope(
      overrides: [shopConfigProvider.overrideWithValue(joud), dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
      child: MaterialApp(theme: buildTheme(joud.colors), home: Directionality(textDirection: TextDirection.rtl, child: home)),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    return f;
  }

  Future<FakeBackend> waiting(WidgetTester t, {bool saudi = true}) async {
    final clock = _Clock();
    final f = FakeBackend(signedInAs: Role.sales, clock: clock);
    f.auth.publish(const AuthState(AuthStatus.blocked, email: 'salem@x.com', deviceState: 'pending'));
    return pump(t, const LoginScreen(), saudi: saudi, backend: f);
  }

  test('the server answer and its refusals', () {
    final now = DateTime(2026, 12, 30, 10);
    final h = DeviceHelp.fromJson({'device': true, 'last_at': '2026-12-30T07:00:00Z', 'wait_seconds': 120, 'left_today': 2, 'status': 'open'}, now: now);
    expect((h.sent, h.leftToday, h.status, h.waitAt(now).inSeconds), (true, 2, 'open', 120));
    expect(h.canSendAt(now), isFalse);
    expect(h.canSendAt(now.add(const Duration(minutes: 3))), isTrue);
    expect(DeviceHelp.fromJson(const {'device': false}).canSendAt(now), isFalse);
    expect(deviceHelpClock(const Duration(minutes: 4, seconds: 5)), '4:05');
    expect(deviceHelpError('too_many').code, 'rate');
    expect(deviceHelpError('not_pending').messageAr, contains('تحديث'));
  });

  testWidgets('Saudi base: ask, then wait 5 minutes for one more', (t) async {
    final f = await waiting(t);
    expect(find.text('جهاز جديد بانتظار الموافقة'), findsOneWidget);
    expect(k('deviceHelpAsk'), findsOneWidget);
    expect(k('blockedRecheck'), findsOneWidget, reason: '«تحديث» stays');
    await t.enterText(k('deviceHelpNote'), '  موظف جديد، جهاز الكاشير  ');
    await t.tap(k('deviceHelpAsk'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(f.deviceHelp.sends.single.note, 'موظف جديد، جهاز الكاشير');
    expect(find.text('تم إرسال طلبك، وسيُراجع خلال وقت قصير.'), findsOneWidget);
    expect(k('deviceHelpNote'), findsNothing);
    expect(find.text('إعادة الإرسال بعد 5:00'), findsOneWidget);
    expect(t.widget<PillButton>(k('deviceHelpResend')).onPressed, isNull);
    await t.pump(const Duration(seconds: 1));
    expect(find.text('إعادة الإرسال بعد 4:59'), findsOneWidget);
    // five minutes later (the demo's clock moves too)
    (f.clock as _Clock).t = (f.clock as _Clock).t.add(const Duration(minutes: 5));
    await t.pump(const Duration(minutes: 5));
    expect(find.text('أعد إرسال الطلب'), findsOneWidget);
    expect(t.widget<PillButton>(k('deviceHelpResend')).onPressed, isNotNull);
    await t.tap(k('deviceHelpResend'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(f.deviceHelp.sends.length, 2);
    expect(find.text('إعادة الإرسال بعد 5:00'), findsOneWidget);
    (f.clock as _Clock).t = (f.clock as _Clock).t.add(const Duration(minutes: 5));
    await t.pump(const Duration(minutes: 5));
    await t.tap(k('deviceHelpResend'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(f.deviceHelp.sends.length, 3);
    expect(find.text('وصلت إلى حد الطلبات لهذا اليوم.'), findsOneWidget, reason: 'three a day');
    expect(k('deviceHelpResend'), findsNothing);
  });

  testWidgets('a restart shows what was sent and the time left', (t) async {
    final clock = _Clock();
    final f = FakeBackend(signedInAs: Role.sales, clock: clock);
    await f.deviceHelp.request('');
    clock.t = clock.t.add(const Duration(minutes: 2));
    f.auth.publish(const AuthState(AuthStatus.blocked, email: 'salem@x.com', deviceState: 'pending'));
    await pump(t, const LoginScreen(), backend: f);
    expect(k('deviceHelpSent'), findsOneWidget);
    expect(find.text('إعادة الإرسال بعد 3:00'), findsOneWidget);
  });

  testWidgets('Dar Dahab: unchanged, no button', (t) async {
    await waiting(t, saudi: false);
    expect(find.text('جهاز جديد بانتظار الموافقة'), findsOneWidget);
    expect(k('deviceHelp'), findsNothing);
    expect(k('blockedRecheck'), findsOneWidget);
  });

  testWidgets('a blocked device gets no request button', (t) async {
    final f = FakeBackend(signedInAs: Role.sales, clock: _Clock());
    f.auth.publish(const AuthState(AuthStatus.blocked, email: 'salem@x.com', deviceState: 'blocked'));
    await pump(t, const LoginScreen(), backend: f);
    expect(k('deviceHelp'), findsNothing);
  });

  group('«تم قبول طلبك، تفضل إلى المحادثة»', () {
    testWidgets('accepted while away: dot on the account chip and a row in its sheet; opening the chat clears it', (t) async {
      final f = FakeBackend(signedInAs: Role.owner, seed: false)..supportSessions.acceptAfter = null;
      await f.supportSessions.request('السعر');
      await pump(t, const Scaffold(body: Center(child: AccountChip())), backend: f);
      Badge dot() => t.widget<Badge>(k('chatDot'));
      expect(dot().isLabelVisible, isFalse, reason: 'still waiting');
      f.supportSessions.accept();
      await t.pump(SupportWatch.waiting);
      await t.pump(const Duration(milliseconds: 50));
      expect(dot().isLabelVisible, isTrue);
      await t.tap(find.byType(AccountChip));
      await t.pumpAndSettle();
      expect(find.text('تم قبول طلبك، تفضل إلى المحادثة'), findsOneWidget);
      await t.tap(k('supportAccepted'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(SupportChatPage), findsOneWidget);
      await t.pump(const Duration(milliseconds: 300));
      final c = ProviderScope.containerOf(t.element(find.byType(SupportChatPage)));
      expect(c.read(supportAcceptedProvider), isFalse, reason: 'seen');
      Navigator.of(t.element(find.byType(SupportChatPage))).pop();
      await t.pumpAndSettle();
      expect(dot().isLabelVisible, isFalse);
    });

    testWidgets('nothing asked: one look, no timer, no dot', (t) async {
      final f = FakeBackend(signedInAs: Role.owner, seed: false);
      await pump(t, const Scaffold(body: Center(child: AccountChip())), backend: f);
      expect(t.widget<Badge>(k('chatDot')).isLabelVisible, isFalse);
      final c = ProviderScope.containerOf(t.element(find.byType(AccountChip)));
      expect(c.read(supportWatchProvider)?.status, SupportSessionStatus.none);
    });

    testWidgets('Dar Dahab: no sessions, nothing looks', (t) async {
      final f = FakeBackend(signedInAs: Role.owner, seed: false);
      await t.pumpWidget(ProviderScope(
        overrides: [shopConfigProvider.overrideWithValue(joud), dataBackendProvider.overrideWithValue(DataBackend.fake(f)), supportSessionsProvider.overrideWithValue(null)],
        child: MaterialApp(theme: buildTheme(joud.colors), home: const Scaffold(body: Center(child: AccountChip()))),
      ));
      await t.pump();
      final c = ProviderScope.containerOf(t.element(find.byType(AccountChip)));
      expect(c.read(supportWatchProvider), isNull);
      expect(c.read(supportAcceptedProvider), isFalse);
    });
  });
}
