import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/devices/devices_page.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/admin_widgets_test.dart' show shop;

Future<void> _pump(WidgetTester t, FakeBackend f, Widget home) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
      child: MaterialApp(theme: buildTheme(shop.colors), home: Directionality(textDirection: TextDirection.rtl, child: home)),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

void main() {
  test('server answer', () {
    final d = ShopDevices.fromJson({
      'enabled': true,
      'staff_limit': 1,
      'devices': [
        {'id': 'a', 'email': 'salem@x.com', 'role': 'sales', 'platform': 'web', 'label': '', 'status': 'pending'},
        {'id': 'b', 'email': 'o@x.com', 'role': 'owner', 'platform': 'android', 'label': 'Pixel', 'status': 'approved', 'current': true},
      ],
      'staff': [
        {'member_id': 'm', 'email': 'salem@x.com', 'locked': false, 'by_developer': true},
      ],
    });
    expect((d.waiting.single.person, d.waiting.single.label, d.shopLimit, d.staffLimit), ('salem', 'متصفح', null, 1));
    expect((d.devices[1].label, d.devices[1].current), ('أندرويد · Pixel', true));
    expect(d.staff.single.locked, isTrue);
    expect(ShopDevices.fromJson(const {}).enabled, isFalse);
  });

  test('access_status carries the device state; an older server means ok', () {
    expect(AccessStatus.fromJson(const {'device_state': 'pending'}).deviceState, 'pending');
    expect(AccessStatus.fromJson(const {}).deviceState, 'ok');
    expect(const AuthState(AuthStatus.blocked, deviceState: 'pending').sameAs(const AuthState(AuthStatus.blocked)), isFalse);
  });

  testWidgets('owner page: limit, block, approve, lock', (t) async {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    await _pump(t, f, const DevicesPage());
    expect(find.text('بانتظار الموافقة'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('approve3')));
    await t.pump(const Duration(milliseconds: 50));
    expect((await f.devices.load()).devices[2].status, DeviceStatus.pending, reason: 'over his limit');
    await t.pump(const Duration(seconds: 5));
    await t.tap(find.byKey(const ValueKey('block2')));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const ValueKey('approve3')));
    await t.pump(const Duration(milliseconds: 50));
    expect((await f.devices.load()).devices[2].status, DeviceStatus.approved);
    expect(find.byKey(const ValueKey('block1')), findsNothing, reason: 'not the device in hand');
    await t.tap(find.descendant(of: find.byKey(const ValueKey('lockسالم')), matching: find.byType(Switch)));
    await t.pump(const Duration(milliseconds: 50));
    expect((await f.devices.load()).staff.first.locked, isTrue);
  });

  testWidgets('owner page: last seen, sign out every other device', (t) async {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true);
    await _pump(t, f, const DevicesPage());
    expect(find.text('متصل الآن'), findsOneWidget);
    expect(find.text('آخر ظهور: قبل 2 ساعة'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('signOutAll')));
    await t.pumpAndSettle();
    await t.tap(find.text('خروج'));
    await t.pumpAndSettle();
    expect(f.devices.signOuts, 1);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('a new device sees the waiting screen and can re-check', (t) async {
    final f = FakeBackend(signedInAs: Role.sales);
    f.auth.publish(const AuthState(AuthStatus.blocked, email: 'a@x.com', deviceState: 'pending'));
    await _pump(t, f, const LoginScreen());
    expect(find.text('جهاز جديد بانتظار الموافقة'), findsOneWidget);
    expect(find.byKey(const ValueKey('blockedRecheck')), findsOneWidget);
  });

  test('read-only view refuses every write until lifted', () {
    final lock = WriteLock(store: MemoryStore(), clock: const SystemClock(), currentBuild: 1);
    lock.setViewOnly(true);
    expect(lock.reason, WriteLockReason.offline);
    expect(lock.refusal(), isNotNull);
    lock.setViewOnly(false);
    expect(lock.refusal(), isNull);
  });
}
