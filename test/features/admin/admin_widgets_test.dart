import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/admin/license_gate.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

Future<void> pump(WidgetTester t, FakeBackend f, Widget home, {bool gate = false}) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        locale: const Locale('ar'),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: gate ? LicenseGate(child: w!) : w!),
        home: home,
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

void main() {
  group('license gate', () {
    testWidgets('suspended license: full-screen stop, data untouched', (t) async {
      final f = FakeBackend(signedInAs: Role.sales);
      final sales = f.salesT.length;
      f.license.set(LicenseState(info: const LicenseInfo(active: false), checkedAt: f.clock.now()));
      await pump(t, f, const Scaffold(body: Text('APP')), gate: true);
      expect(find.byKey(const ValueKey('licenseLocked')), findsOneWidget);
      expect(find.text(licenseStoppedAr), findsOneWidget);
      expect(find.text('APP'), findsNothing);
      expect(f.salesT.length, sales);
      await t.tap(find.text('إعادة المحاولة'));
      expect(f.license.refreshes, 1);
    });

    testWidgets('expired / offline too long lock; active shows the app', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      f.license.set(LicenseState(info: const LicenseInfo(type: LicenseType.until, until: '2026-11-04'), checkedAt: f.clock.now()));
      await pump(t, f, const Scaffold(body: Text('APP')), gate: true);
      expect(find.text(licenseStoppedAr), findsOneWidget);
      f.license.set(LicenseState(info: LicenseInfo.permanent, checkedAt: f.clock.now().subtract(const Duration(days: 11))));
      await t.pump();
      await t.pump();
      expect(find.text('لازم نتأكد من الترخيص'), findsOneWidget);
      f.license.set(LicenseState(info: LicenseInfo.permanent, checkedAt: f.clock.now()));
      await t.pump();
      await t.pump();
      expect(find.text('APP'), findsOneWidget);
    });

    testWidgets('offline lock offers read-only; a suspended license does not', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      f.license.set(LicenseState(info: LicenseInfo.permanent, checkedAt: f.clock.now().subtract(const Duration(days: 11))));
      await pump(t, f, const Scaffold(body: Text('APP')), gate: true);
      await t.tap(find.byKey(const ValueKey('licenseReadOnly')));
      await t.pump();
      expect(find.text('APP'), findsOneWidget);
      f.license.set(LicenseState(info: const LicenseInfo(active: false), checkedAt: f.clock.now()));
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('licenseLocked')), findsOneWidget);
      expect(find.byKey(const ValueKey('licenseReadOnly')), findsNothing);
    });

    testWidgets('owner gets the expiry banner, sales does not; resume re-checks', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      f.license.set(LicenseState(info: const LicenseInfo(type: LicenseType.until, until: '2026-11-08'), checkedAt: f.clock.now()));
      await pump(t, f, const Scaffold(body: Text('APP')), gate: true);
      expect(find.byKey(const ValueKey('licenseBanner')), findsOneWidget);
      expect(find.textContaining('بعد 3 أيام'), findsOneWidget);
      expect(find.text('APP'), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(f.license.refreshes, 1);

      final g = FakeBackend(signedInAs: Role.sales);
      g.license.set(f.license.current);
      await pump(t, g, const Scaffold(body: Text('APP')), gate: true);
      expect(find.byKey(const ValueKey('licenseBanner')), findsNothing);
    });

    testWidgets('developer is never locked', (t) async {
      final f = FakeBackend()..auth.signInAsDeveloper();
      f.license.set(const LicenseState(info: LicenseInfo(active: false)));
      await pump(t, f, const Scaffold(body: Text('APP')), gate: true);
      expect(find.text('APP'), findsOneWidget);
    });
  });

  testWidgets('login shows the blocked message with the reason', (t) async {
    final f = FakeBackend();
    f.auth.publish(const AuthState(AuthStatus.blocked, email: 'samer@dardahab.com', reason: 'مخالفة'));
    await pump(t, f, const LoginScreen());
    expect(find.byKey(const ValueKey('blockedTitle')), findsOneWidget);
    expect(find.text(blockedMessageAr), findsOneWidget);
    expect(find.textContaining('مخالفة'), findsOneWidget);
    f.auth.publish(const AuthState(AuthStatus.expired, email: 'x@x.com'));
    await t.pump();
    expect(find.text(accessExpiredAr), findsOneWidget);
  });

  group('لوحة المطوّر', () {
    Future<FakeBackend> dev(WidgetTester t) async {
      final f = FakeBackend()..auth.signInAsDeveloper();
      await pump(t, f, const AdminScreen());
      await t.pumpAndSettle();
      return f;
    }

    testWidgets('license: suspend with confirmation, then set an end date', (t) async {
      final f = await dev(t);
      expect(find.text('لوحة المطوّر'), findsOneWidget);
      expect(find.byKey(const ValueKey('licStatus')), findsOneWidget);
      expect(find.text('فعّال'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('licToggle')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'إيقاف'));
      await t.pumpAndSettle();
      expect(f.admin.license.active, isFalse);
      expect(f.license.current.check(f.clock.now()).locked, isTrue);
      expect(find.text('موقوف'), findsOneWidget);

      await t.tap(find.text('لحد تاريخ'));
      await t.pump();
      expect(find.byKey(const ValueKey('licUntil')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('licSave')));
      await t.pumpAndSettle();
      expect(f.admin.license.type, LicenseType.until);
      expect(f.admin.license.until, '2026-11-05');
    });

    testWidgets('members: who added, last login, block with reason', (t) async {
      final f = await dev(t);
      await t.tap(find.text('الموظفون'));
      await t.pumpAndSettle();
      final samer = f.membersT.values.firstWhere((m) => m.email == 'samer@dardahab.com');
      expect(find.byKey(ValueKey('am_${samer.id}')), findsOneWidget);
      expect(find.textContaining('آخر دخول'), findsWidgets);
      expect(find.byKey(const ValueKey('noUnconfirmed')), findsOneWidget);
      await t.tap(find.byKey(ValueKey('am_${samer.id}')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('amReason')), 'ما عاد يشتغل');
      await t.tap(find.byKey(const ValueKey('amBlock')));
      await t.pumpAndSettle();
      expect(f.membersT[samer.id]!.blockedByDeveloper, isTrue);
      expect(f.membersT[samer.id]!.blockedReason, 'ما عاد يشتغل');
      expect(find.text('موقوف'), findsWidgets);
    });

    testWidgets('unconfirmed sign-ups get «تأكيد الحساب»', (t) async {
      final f = FakeBackend()..auth.signInAsDeveloper();
      f.admin.unconfirmed.add(const UnconfirmedUser(id: 'u9', email: 'nine@x.com', createdAt: null));
      await pump(t, f, const AdminScreen());
      await t.pumpAndSettle();
      await t.tap(find.text('الموظفون'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('confirm_u9')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(TextButton, 'تأكيد'));
      await t.pumpAndSettle();
      expect(f.admin.unconfirmed, isEmpty);
      expect(find.byKey(const ValueKey('noUnconfirmed')), findsOneWidget);
    });

    testWidgets('sign-in log highlights denied attempts and filters them', (t) async {
      final f = FakeBackend();
      await expectLater(f.auth.signInWithEmail('stranger@x.com', 'x'), throwsA(isA<AuthException>()));
      await f.auth.signInWithEmail('samer@dardahab.com', 'x');
      f.auth.signInAsDeveloper();
      await pump(t, f, const AdminScreen());
      await t.pumpAndSettle();
      await t.tap(find.text('سجل الدخول'));
      await t.pumpAndSettle();
      final denied = f.authEventsT.firstWhere((e) => e.outcome.denied);
      final ok = f.authEventsT.firstWhere((e) => !e.outcome.denied);
      expect(find.byKey(ValueKey('evDenied_${denied.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('ev_${ok.id}')), findsOneWidget);
      await t.tap(find.text('المرفوضة'));
      await t.pumpAndSettle();
      expect(find.byKey(ValueKey('ev_${ok.id}')), findsNothing);
      expect(find.byKey(ValueKey('evDenied_${denied.id}')), findsOneWidget);
    });
  });

  testWidgets('owner sets a member access date; roles exclude owner', (t) async {
    final f = FakeBackend(signedInAs: Role.owner);
    await pump(t, f, const EmployeesPage());
    await t.enterText(find.byKey(const ValueKey('emEmail')), 'temp@x.com');
    await t.tap(find.text('لتاريخ معيّن'));
    await t.pump();
    expect(find.byKey(const ValueKey('accDate')), findsOneWidget);
    await t.tap(find.text('إرسال دعوة'));
    await t.pumpAndSettle();
    final m = f.membersT.values.firstWhere((m) => m.email == 'temp@x.com');
    expect(m.accessUntil, '2026-11-05');
    expect(find.textContaining('صلاحية لحد 2026-11-05'), findsOneWidget);

    // clear it again from the row
    await t.tap(find.byKey(ValueKey('acc_${m.id}')));
    await t.pumpAndSettle();
    await t.tap(find.text('مفتوحة').last);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('accSave')));
    await t.pumpAndSettle();
    expect(f.membersT[m.id]!.accessUntil, isNull);

    await t.tap(find.byKey(const ValueKey('emRole')));
    await t.pumpAndSettle();
    expect(find.widgetWithText(PopupMenuItem<Role>, Role.manager.labelAr), findsOneWidget);
    expect(find.widgetWithText(PopupMenuItem<Role>, Role.owner.labelAr), findsNothing);
  });
}
