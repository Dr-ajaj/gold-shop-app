import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart' as hdr;
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/updater_providers.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

class _Clock implements AppClock {
  _Clock(this.t);
  DateTime t;
  @override
  DateTime now() => t;
}

/// Owner signed in, lock loaded at [_t0] then the clock moved 4 days on.
Future<(FakeBackend, WriteLock, SyncQueue)> _lockedBackend({Duration offline = const Duration(days: 11), int build = 13}) async {
  final b = FakeBackend(signedInAs: Role.owner);
  final clock = _Clock(DateTime(2026, 11, 5, 10));
  final l = WriteLock(store: MemoryStore(), clock: clock, currentBuild: build);
  await l.load();
  clock.t = clock.t.add(offline);
  b.writeLock = l;
  final q = SyncQueue(MemoryStore());
  b.writeHook = (t, k, r) => q.enqueue(t, k, r);
  return (b, l, q);
}

Future<void> _pumpApp(WidgetTester t, FakeBackend f, {UpdateChecker? checker, int build = 13}) async {
  t.view.physicalSize = const Size(393, 852);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      biometricProvider.overrideWithValue(_NoBiometric()),
      dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
      appBuildProvider.overrideWithValue(build),
      updateCheckerProvider.overrideWithValue(checker ?? UpdateChecker(platformKey: 'android', fetch: (_) async => throw const SocketException('offline'))),
      // Android: no free-build (iOS) chip in the header (the test font's wide
      // glyphs would not leave room for it next to the update chip).
      hdr.freeExpiryProvider.overrideWith((ref) async => null),
    ],
    child: GoldShopApp(router: buildRouter(auth: f.auth)),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
}

UpdateChecker _manifest(int build, {int? minBuild}) => UpdateChecker(
  platformKey: 'android',
  fetch: (_) async => minBuild == null
      ? '{"version":"1.2.9","build":$build,"platforms":{"android":{"display_version":"1.2.9","build":$build,"url":"https://x/a.apk"}}}'
      : '{"version":"1.3.0","build":$build,"min_build":$minBuild,"platforms":{"android":{"display_version":"1.3.0","build":$build,"min_build":$minBuild,"url":"https://x/a.apk"}}}',
);

void main() {
  graceTests();
  testWidgets('locked: banner on the main screen, a sale is refused with the message, nothing queued', (t) async {
    final (b, _, q) = await _lockedBackend();
    await _pumpApp(t, b);
    expect(find.byKey(const ValueKey('writeLockBanner')), findsOneWidget);
    expect(find.text(WriteLock.offlineMessageAr), findsOneWidget);

    final c = ProviderScope.containerOf(t.element(find.byType(GoldShopApp)));
    final before = b.salesT.length;
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await t.pump(const Duration(milliseconds: 500));
    final inputs = find.byType(TextField);
    await t.enterText(inputs.at(0), '110.5');
    await t.enterText(inputs.at(1), '4.31');
    await t.enterText(inputs.at(2), '535');
    await t.pump();
    final save = find.text('حفظ').last;
    await t.ensureVisible(save);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(save);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text(WriteLock.offlineMessageAr), findsNWidgets(2)); // banner + form error
    expect(b.salesT.length, before);
    expect(q.pending, 0);
  });

  testWidgets('no banner for the developer, nor when unlocked', (t) async {
    final (b, l, _) = await _lockedBackend();
    b.auth.publish(const AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true)));
    await _pumpApp(t, b);
    expect(find.byKey(const ValueKey('writeLockBanner')), findsNothing);

    b.auth.signInAs(Role.owner);
    await t.pump();
    expect(find.byKey(const ValueKey('writeLockBanner')), findsOneWidget);
    await l.markVerified();
    await t.pump();
    expect(find.byKey(const ValueKey('writeLockBanner')), findsNothing);
  });

  testWidgets('update check: a newer build locks (outdated)', (t) async {
    final (b, l, _) = await _lockedBackend(offline: Duration.zero);
    await _pumpApp(t, b, checker: _manifest(14));
    await t.pump(const Duration(milliseconds: 100));
    expect(l.requiredBuildSeen, 14);
    expect(l.reason, WriteLockReason.outdated);
    expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget); // existing gate while online
  });

  testWidgets('update check: an OPTIONAL newer build only shows the dot (no gate, no lock)', (t) async {
    final (b, l, _) = await _lockedBackend();
    expect(l.reason, WriteLockReason.offline);
    await _pumpApp(t, b, checker: _manifest(14, minBuild: 13));
    await t.pump(const Duration(milliseconds: 100));
    expect(l.requiredBuildSeen, 0);
    expect(l.reason, WriteLockReason.none); // the read counts as verified
    expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
    expect(find.byKey(const ValueKey('writeLockBanner')), findsNothing);
    final c = ProviderScope.containerOf(t.element(find.byType(GoldShopApp)));
    expect(c.read(updateBadgeProvider), isTrue);
    expect(c.read(knownUpdateProvider)?.build, 14);
  });

  testWidgets('update check: a REQUIRED min_build gates and locks', (t) async {
    final (b, l, _) = await _lockedBackend(offline: Duration.zero);
    await _pumpApp(t, b, checker: _manifest(15, minBuild: 14));
    await t.pump(const Duration(milliseconds: 100));
    expect(l.requiredBuildSeen, 14);
    expect(l.reason, WriteLockReason.outdated);
    expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget);
  });

  testWidgets('update check: up to date verifies and unlocks', (t) async {
    final (b2, l2, _) = await _lockedBackend();
    expect(l2.reason, WriteLockReason.offline);
    await _pumpApp(t, b2, checker: _manifest(13));
    await t.pump(const Duration(milliseconds: 100));
    expect(l2.reason, WriteLockReason.none);
    expect(find.byKey(const ValueKey('writeLockBanner')), findsNothing);
  });

  testWidgets('developer panel: «مهلة» +7 and cancel', (t) async {
    final b = FakeBackend();
    b.auth.signInAsDeveloper();
    final l = WriteLock(store: MemoryStore(), clock: b.clock, currentBuild: 13);
    await l.load();
    b.writeLock = l;
    await t.binding.setSurfaceSize(const Size(500, 2400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(ProviderScope(
      overrides: [shopConfigProvider.overrideWithValue(_shop), dataBackendProvider.overrideWithValue(DataBackend.fake(b))],
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: Scaffold(body: SingleChildScrollView(child: LicenseCard(shop: await b.admin.shops().then((s) => s.first)))),
      ),
    ));
    await t.pump();
    expect(find.byKey(const ValueKey('graceCard')), findsOneWidget);
    expect(find.text('لا يوجد'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('grace7')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(b.admin.lockGraceUntil, isNotNull);
    expect(l.graceUntil, b.admin.lockGraceUntil);
    expect(find.descendant(of: find.byKey(const ValueKey('graceStatus')), matching: find.textContaining('لحد ')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('graceCancel')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(b.admin.lockGraceUntil, isNull);
    expect(l.graceUntil, isNull);
    await t.pump(const Duration(seconds: 5)); // toasts
  });
}

void graceTests() {
  testWidgets('«مهلة»: no «تحديث مطلوب» block while the grace runs', (t) async {
    final (b, l, _) = await _lockedBackend(offline: Duration.zero);
    await l.setGrace(DateTime(2026, 11, 5, 10).add(const Duration(days: 14)));
    await _pumpApp(t, b, checker: _manifest(14));
    await t.pump(const Duration(milliseconds: 100));
    expect(l.requiredBuildSeen, 14);
    expect(l.reason, WriteLockReason.none);
    expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
    await l.setGrace(null);
    await t.pump();
    expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget);
  });

  testWidgets('«مهلة» extends the license offline lock; rolled-back clock does not', (t) async {
    final (b, l, _) = await _lockedBackend(offline: const Duration(days: 12));
    b.license.set(LicenseState(info: LicenseInfo.permanent, checkedAt: DateTime(2026, 11, 5, 10).subtract(const Duration(days: 12))));
    await _pumpApp(t, b);
    expect(find.byKey(const ValueKey('licenseLocked')), findsOneWidget);
    await l.setGrace(DateTime(2026, 11, 5, 10).add(const Duration(days: 17)));
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('licenseLocked')), findsNothing);
    expect(find.byKey(const ValueKey('writeLockBanner')), findsNothing);
  });
}
