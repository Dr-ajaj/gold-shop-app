/// «دخول الدعم بموافقة المحل» (v199) on the screen, with fake repos: the
/// owner's prompt, the pause screen, the developer's waiting screen.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/support_consent/support_gate.dart';
import 'package:material_ui/material_ui.dart';

const _dev = AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@x.test', role: Role.owner, isDeveloper: true, memberId: 'm0'));

Future<void> _pump(WidgetTester t, FakeBackend b, SupportConsentService? svc) async {
  final json = (jsonDecode(File('shops/al_joud/shop.json').readAsStringSync()) as Map).cast<String, Object?>();
  final shop = ShopConfig.fromJson('al_joud', json, dir: 'shops/al_joud');
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
      supportConsentProvider.overrideWithValue(svc),
    ],
    child: MaterialApp(
      theme: buildTheme(shop.colors),
      home: const Directionality(textDirection: TextDirection.rtl, child: SupportGate(child: Scaffold(body: Text('شاشة المحل')))),
    ),
  ));
  await _settle(t);
}

Future<void> _settle(WidgetTester t, [Duration first = Duration.zero]) async {
  await t.pump(first);
  for (var i = 0; i < 4; i++) {
    await t.pump();
  }
}

Future<void> _done(WidgetTester t) async => t.pumpWidget(const SizedBox()); // stops the gate's timer

void main() {
  test('support_state() as the server sends it', () {
    final s = SupportConsentState.fromJson({
      'on': true, 'developer': true, 'id': 'a', 'status': 'pending', 'expires_at': '2026-12-29T10:15:00Z',
      'ask': null, 'paused': false,
    });
    expect(s.developerLocked, isTrue);
    expect(s.expiresAt, isNotNull);
    final m = SupportConsentState.fromJson({'on': true, 'developer': false, 'status': 'none', 'ask': {'id': 'r'}, 'paused': true});
    expect(m.ask?.id, 'r');
    expect(m.paused, isTrue);
    expect(m.developerLocked, isFalse);
  });

  test('the steps in سجل النشاط, the developer named only «الدعم الفني»', () {
    final e = ActivityEntry.fromRow({'id': '1', 'at': '2026-12-29T10:00:00Z', 'action': 'edit', 'entity': 'support_access', 'details': {'step': 'requested'}});
    expect(e.who, 'الدعم الفني');
    expect(e.summary, 'طلب الدخول لإجراء تعديل');
    expect(supportStepAr('approved'), 'وافق على دخول الدعم الفني');
    expect(supportStepAr('ended_signed_out'), 'انتهت جلسة الدعم وعاد التطبيق للعمل');
  });

  testWidgets('no service (Dar Dahab, old server): the app as before', (t) async {
    await _pump(t, FakeBackend(signedInAs: Role.owner, seed: false), null);
    expect(find.text('شاشة المحل'), findsOneWidget);
    expect(find.byKey(const ValueKey('supportAsk')), findsNothing);
    await _done(t);
  });

  testWidgets('switched off: nothing changes, also for the developer', (t) async {
    final b = FakeBackend(seed: false)..auth.publish(_dev);
    final svc = FakeSupportConsent(developer: true, initial: SupportConsentState.off);
    await _pump(t, b, svc);
    expect(find.text('شاشة المحل'), findsOneWidget);
    expect(find.byKey(const ValueKey('supportWait')), findsNothing);
    await _done(t);
  });

  testWidgets('owner: asked, «موافق» → the app pauses, then goes on by itself', (t) async {
    final svc = FakeSupportConsent(initial: const SupportConsentState(on: true, ask: SupportAsk(id: 'r1')));
    await _pump(t, FakeBackend(signedInAs: Role.owner, seed: false), svc);
    expect(find.text('الدعم الفني يطلب الدخول لإجراء تعديل'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('supportApprove')));
    await _settle(t);
    expect(svc.calls, contains('answer:true'));
    expect(find.byKey(const ValueKey('supportPause')), findsOneWidget);
    expect(find.text('التطبيق متوقف مؤقتاً'), findsOneWidget);
    expect(find.byKey(const ValueKey('supportAsk')), findsNothing);
    // He signed out: the next look resumes the app.
    svc.current = const SupportConsentState(on: true);
    await _settle(t, supportPollEvery);
    expect(find.byKey(const ValueKey('supportPause')), findsNothing);
    expect(find.text('شاشة المحل'), findsOneWidget);
    await _done(t);
  });

  testWidgets('owner: «رفض» → no pause', (t) async {
    final svc = FakeSupportConsent(initial: const SupportConsentState(on: true, ask: SupportAsk(id: 'r1')));
    await _pump(t, FakeBackend(signedInAs: Role.owner, seed: false), svc);
    await t.tap(find.byKey(const ValueKey('supportReject')));
    await _settle(t);
    expect(svc.calls, contains('answer:false'));
    expect(find.byKey(const ValueKey('supportPause')), findsNothing);
    expect(find.byKey(const ValueKey('supportAsk')), findsNothing);
    await _done(t);
  });

  testWidgets('developer: asks by itself and waits; the shop is not shown', (t) async {
    final b = FakeBackend(seed: false)..auth.publish(_dev);
    final svc = FakeSupportConsent(developer: true);
    await _pump(t, b, svc);
    expect(svc.calls.first, 'request');
    expect(find.text('بانتظار موافقة المحل'), findsOneWidget);
    expect(find.text('شاشة المحل'), findsNothing);
    // The shop says yes: in, and a heartbeat each minute.
    svc.current = const SupportConsentState(on: true, developer: true, id: 'req', status: SupportStatus.approved);
    await _settle(t, supportWaitPollEvery);
    expect(find.text('شاشة المحل'), findsOneWidget);
    await _settle(t, supportBeatEvery);
    expect(svc.calls.where((c) => c.startsWith('beat')), isNotEmpty);
    await _done(t);
  });

  testWidgets('developer: «رفض المحل الدخول» and he stays out', (t) async {
    final b = FakeBackend(seed: false)..auth.publish(_dev);
    final svc = FakeSupportConsent(developer: true);
    await _pump(t, b, svc);
    svc.current = const SupportConsentState(on: true, developer: true, id: 'req', status: SupportStatus.rejected);
    await _settle(t, supportWaitPollEvery);
    expect(find.text('رفض المحل الدخول'), findsOneWidget);
    expect(find.text('شاشة المحل'), findsNothing);
    expect(find.byKey(const ValueKey('supportAskAgain')), findsOneWidget);
    await _done(t);
  });
}
