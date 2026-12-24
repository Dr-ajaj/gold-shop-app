import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/app/routes.dart';
import 'package:gold_shop_app/core/config/env.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart' show sessionIdOf;
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/app_updater.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

List<Override> _overrides(FakeBackend f) => [
  shopConfigProvider.overrideWithValue(shop),
  lockStoreProvider.overrideWithValue(InMemoryLockStore()),
  biometricProvider.overrideWithValue(_NoBiometric()),
  dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
  updateCheckerProvider.overrideWithValue(UpdateChecker(platformKey: 'ios', fetch: (_) async => throw const SocketException('offline'))),
];

Future<void> _pumpApp(WidgetTester t, FakeBackend f) async {
  t.view.physicalSize = const Size(393, 852);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(overrides: _overrides(f), child: GoldShopApp(router: buildRouter(auth: f.auth))));
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpScreen(WidgetTester t, FakeBackend f, Widget screen) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: _overrides(f),
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

void main() {
  // ---------------------------------------------------------------- 1. developer panel
  group('developer panel is invisible to everyone else', () {
    test('router: only a developer reaches /admin (deep links included)', () {
      const owner = AuthState(AuthStatus.signedIn, user: AppUser(id: 'o', email: 'o@x.com', role: Role.owner));
      const devMember = AuthState(AuthStatus.signedIn, user: AppUser(id: 'd', email: 'd@x.com', role: Role.owner, isDeveloper: true));
      expect(authRedirect(owner, Routes.admin), Routes.main);
      expect(authRedirect(const AuthState(AuthStatus.notMember, email: 'p@x.com'), Routes.admin), Routes.login);
      expect(authRedirect(const AuthState.signedOut(), Routes.admin), Routes.login);
      expect(authRedirect(const AuthState(AuthStatus.blocked), Routes.admin), Routes.login);
      expect(authRedirect(devMember, Routes.admin), isNull);
    });

    for (final role in Role.values) {
      testWidgets('settings: no developer row for ${role.key}', (t) async {
        await _pumpScreen(t, FakeBackend(signedInAs: role), const SettingsScreen());
        for (final h in find.byWidgetPredicate((w) => '${w.key}'.contains('groupHeader_')).evaluate().toList()) {
          await t.tap(find.byWidget(h.widget));
          await t.pumpAndSettle();
        }
        expect(find.byKey(const ValueKey('row_لوحة المطوّر')), findsNothing);
        expect(find.textContaining('لوحة المطوّر'), findsNothing);
      });
    }

    testWidgets('settings: the developer (also a member) sees the row', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      final u = f.auth.current.user!;
      f.auth.publish(AuthState(AuthStatus.signedIn, user: AppUser(id: u.id, email: u.email, role: u.role, memberId: u.memberId, isDeveloper: true)));
      await _pumpScreen(t, f, const SettingsScreen());
      await t.tap(find.byKey(const ValueKey('groupHeader_app')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('row_لوحة المطوّر')), findsOneWidget);
    });

    test('developer RPCs refuse owners/staff with a generic error', () async {
      for (final role in Role.values) {
        final f = FakeBackend(signedInAs: role);
        await expectLater(f.admin.pendingUsers(), throwsA(isA<DataException>().having((e) => e.code, 'code', 'permission')));
        await expectLater(f.admin.shops(), throwsA(isA<DataException>().having((e) => e.code, 'code', 'permission')));
      }
    });

    test('the developer e-mail is not shipped in the app, its assets or the download pages', () {
      final dirs = ['lib', 'shops', 'distribution', 'assets'];
      for (final d in dirs) {
        for (final f in Directory(d).listSync(recursive: true).whereType<File>()) {
          if (!RegExp(r'\.(dart|json|html|txt|svg|js|yaml)$').hasMatch(f.path)) continue;
          final text = f.readAsStringSync();
          expect(text.contains('mohammedajaj'), isFalse, reason: f.path);
        }
      }
    });
  });

  // ---------------------------------------------------------------- 2. sign-up → waiting → developer approval
  group('sign-up waits for approval', () {
    test('new account: pending state, in the developer list, approved → signs in', () async {
      final f = FakeBackend();
      expect(await f.auth.signUpWithEmail('New@X.com', 'secret1'), isTrue); // confirmation e-mail
      await expectLater(f.auth.signInWithEmail('new@x.com', 'secret1'),
          throwsA(isA<AuthException>().having((e) => e.kind, 'kind', AuthErrorKind.pendingApproval)));
      expect(f.auth.current.status, AuthStatus.notMember);
      expect(f.auth.current.email, 'new@x.com');

      f.auth.signInAsDeveloper();
      final pending = await f.admin.pendingUsers();
      expect(pending.map((p) => p.email), contains('new@x.com'));
      await f.admin.approveUser(userId: pending.firstWhere((p) => p.email == 'new@x.com').id, shopId: FakeAdminRepository.shopId, role: Role.viewer);
      await f.auth.signOut();

      final u = await f.auth.signInWithEmail('new@x.com', 'secret1');
      expect(u.role, Role.viewer);
    });

    test('rejected by the developer: state says so', () async {
      final f = FakeBackend();
      await f.auth.signUpWithEmail('r@x.com', 'secret1');
      f.auth.signInAsDeveloper();
      await f.admin.rejectUser(fakeUserId('r@x.com'));
      await f.auth.signOut();
      await expectLater(f.auth.signInWithEmail('r@x.com', 'secret1'), throwsA(isA<AuthException>()));
      expect(f.auth.current.rejected, isTrue);
    });

    testWidgets('login → «حسابك بانتظار الموافقة» screen with code entry, refresh and sign-out', (t) async {
      final f = FakeBackend();
      await f.auth.signUpWithEmail('wait@x.com', 'secret1');
      await _pumpApp(t, f);
      await t.tap(find.text('الدخول بالإيميل'));
      await t.pump();
      await t.enterText(find.byType(TextField).first, 'wait@x.com');
      await t.enterText(find.byType(TextField).last, 'secret1');
      await t.tap(find.text('دخول'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('pendingTitle')), findsOneWidget);
      expect(find.text(pendingApprovalAr), findsOneWidget);
      expect(find.text('wait@x.com'), findsOneWidget);
      expect(find.byKey(const ValueKey('joinCode')), findsOneWidget);
      expect(find.text('تحديث'), findsOneWidget);
      expect(find.textContaining('غير مسجّل'), findsNothing); // no error, a status screen
      expect(find.textContaining('المطوّر'), findsNothing);
      expect(find.text('الرئيسية'), findsNothing);

      // Approved meanwhile → «تحديث» lets them in.
      final id = f.membersT.length;
      f.membersT['m-new-$id'] = Member(id: 'm-new-$id', email: 'wait@x.com', role: Role.sales, userId: fakeUserId('wait@x.com'));
      await t.tap(find.text('تحديث'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('الرئيسية'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- 3. owner invite
  group('owner invite code', () {
    test('code → join request of that shop → owner approves without the developer', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      final code = await f.invites.create();
      expect(code, matches(RegExp(r'^[A-Z2-9]{6}$')));
      // The owner never sees developer data.
      await expectLater(f.admin.pendingUsers(), throwsA(isA<DataException>()));
      await expectLater(f.admin.unconfirmedUsers(), throwsA(isA<DataException>()));
      await f.auth.signOut();

      await f.auth.signUpWithEmail('staff@x.com', 'secret1');
      await expectLater(f.auth.signInWithEmail('staff@x.com', 'secret1'), throwsA(isA<AuthException>()));
      expect(await f.invites.redeem(code.toLowerCase()), 'دار دهب');
      expect(f.auth.current.joinShop, 'دار دهب');
      // One-time code.
      await expectLater(f.invites.redeem(code), throwsA(isA<DataException>()));
      await f.auth.signOut();

      f.auth.signInAs(Role.owner);
      final reqs = await f.invites.requests();
      expect(reqs.single.email, 'staff@x.com');
      await expectLater(f.invites.approve(reqs.single.userId, Role.owner), throwsA(isA<DataException>()));
      await f.invites.approve(reqs.single.userId, Role.sales, accessUntil: '2026-12-31');
      expect(await f.invites.requests(), isEmpty);
      await f.auth.signOut();

      final u = await f.auth.signInWithEmail('staff@x.com', 'secret1');
      expect(u.role, Role.sales);
    });

    test('only the owner manages invites', () async {
      for (final role in [Role.manager, Role.sales, Role.viewer]) {
        final f = FakeBackend(signedInAs: role);
        await expectLater(f.invites.create(), throwsA(isA<DataException>()));
        await expectLater(f.invites.requests(), throwsA(isA<DataException>()));
      }
    });

    test('owner rejects: the account sees it', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      final code = await f.invites.create();
      await f.auth.signOut();
      await f.auth.signUpWithEmail('no@x.com', 'secret1');
      await expectLater(f.auth.signInWithEmail('no@x.com', 'secret1'), throwsA(isA<AuthException>()));
      await f.invites.redeem(code);
      await f.auth.signOut();
      f.auth.signInAs(Role.owner);
      await f.invites.reject(fakeUserId('no@x.com'));
      await f.auth.signOut();
      await expectLater(f.auth.signInWithEmail('no@x.com', 'secret1'), throwsA(isA<AuthException>()));
      expect(f.auth.current.joinRejected, isTrue);
    });

    testWidgets('pending screen: typing the code sends the request to that shop', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      final code = await f.invites.create();
      await f.auth.signOut();
      await f.auth.signUpWithEmail('typed@x.com', 'secret1');
      await expectLater(f.auth.signInWithEmail('typed@x.com', 'secret1'), throwsA(isA<AuthException>()));
      await _pumpApp(t, f);
      expect(find.byKey(const ValueKey('pendingTitle')), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('joinCode')), code);
      await t.tap(find.text('إرسال الرمز'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('وصل طلبك إلى صاحب محل دار دهب'), findsOneWidget);
    });

    testWidgets('owner staff screen: «طلبات الانضمام» → approve with a role', (t) async {
      final f = FakeBackend(signedInAs: Role.owner);
      final code = await f.invites.create();
      await f.auth.signOut();
      await f.auth.signUpWithEmail('joiner@x.com', 'secret1');
      await expectLater(f.auth.signInWithEmail('joiner@x.com', 'secret1'), throwsA(isA<AuthException>()));
      await f.invites.redeem(code);
      await f.auth.signOut();
      f.auth.signInAs(Role.owner);

      await _pumpScreen(t, f, const EmployeesPage());
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('joinRequests')), findsOneWidget);
      expect(find.text('joiner@x.com'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('jrOk_${fakeUserId('joiner@x.com')}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('jrSave')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('joinRequests')), findsNothing);
      expect(f.membersT.values.where((m) => m.email == 'joiner@x.com').single.role, Role.sales);
    });

    testWidgets('staff (not owner) never sees join requests', (t) async {
      await _pumpScreen(t, FakeBackend(signedInAs: Role.manager), const EmployeesPage());
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('joinRequests')), findsNothing);
      expect(find.text('دعوة موظف (QR)'), findsNothing);
    });

    test('access_status: join request / rejection of a non-member', () {
      final a = AccessStatus.fromJson({
        'developer': false,
        'member': null,
        'join_request': {'shop_name': 'دار دهب', 'requested_at': '2026-12-02T10:00:00Z', 'rejected': false},
        'rejected': false,
      });
      expect(a.joinShop, 'دار دهب');
      expect(a.joinRejected, isFalse);
      expect(AccessStatus.fromJson({'rejected': true}).rejected, isTrue);
      expect(AccessStatus.fromJson({'join_request': {'shop_name': 'x', 'rejected': true}}).joinRejected, isTrue);
    });
  });

  // ---------------------------------------------------------------- 4. forced update by build number
  group('forced update compares build numbers', () {
    test('isNewerRelease', () {
      expect(isNewerRelease(remoteBuild: 12, currentBuild: 11, remoteVersion: '1.0.0', currentVersion: '1.2.7'), isTrue);
      expect(isNewerRelease(remoteBuild: 11, currentBuild: 12, remoteVersion: '1.2.7', currentVersion: '1.0.0'), isFalse);
      expect(isNewerRelease(remoteBuild: 12, currentBuild: 12, remoteVersion: '1.0.0', currentVersion: '1.0.0'), isFalse);
      expect(isNewerRelease(remoteBuild: 13, currentBuild: 12, remoteVersion: '1.0.0', currentVersion: '1.0.0'), isTrue);
      // Unknown build on either side: dotted versions.
      expect(isNewerRelease(remoteBuild: 0, currentBuild: 12, remoteVersion: '1.0.1', currentVersion: '1.0.0'), isTrue);
      expect(isNewerRelease(remoteBuild: 13, currentBuild: 0, remoteVersion: '1.0.0', currentVersion: '1.0.0'), isFalse);
    });

    test('manifest: display_version/build for new apps, legacy version for ≤ 1.2.7 apps', () async {
      const manifest = '{"version":"1.0.0","build":12,"platforms":{"android":{"version":"1.2.8","display_version":"1.0.0","build":12,"url":"https://x/a.apk"}}}';
      final c = UpdateChecker(platformKey: 'android', fetch: (_) async => manifest);
      final r = await c.check(shopId: 's', currentVersion: '1.2.7', currentBuild: 11);
      expect((r as UpdateAvailable).info.version, '1.0.0');
      expect(r.info.build, 12);
      expect(await c.check(shopId: 's', currentVersion: '1.0.0', currentBuild: 12), isA<UpToDate>());
      // What a 1.2.7 install computes from the same file (its code compares
      // platforms.<p>.version as a dotted version) → it is told to update.
      final legacy = ((jsonDecode(manifest) as Map)['platforms'] as Map)['android']['version'] as String;
      expect(isNewerVersion(legacy, '1.2.7'), isTrue);
      // The published manifest never blocks the build in pubspec (the one
      // being released), and does block any build below it.
      final today = File('distribution/dar_dahab/latest.json').readAsStringSync();
      final pub = _pubspecVersion();
      final published = UpdateChecker(platformKey: 'android', fetch: (_) async => today);
      expect(await published.check(shopId: 's', currentVersion: pub.version, currentBuild: pub.build), isA<UpToDate>());
      final pubBuild = buildOf((jsonDecode(today) as Map)['build']);
      expect(pubBuild, greaterThan(11));
      expect(await published.check(shopId: 's', currentVersion: '1.0.0', currentBuild: pubBuild - 1), isA<UpdateAvailable>());
    });

    test('min_build: required vs optional, old manifests fall back to build', () async {
      String manifest({Object? top, Object? android}) => jsonEncode({
        'version': '1.3.1',
        'build': 16,
        'min_build': ?top,
        'platforms': {
          'android': {'display_version': '1.3.1', 'build': 16, 'min_build': ?android, 'url': 'https://x/a.apk'},
          'ios': {'display_version': '1.3.1', 'build': 16, 'url': 'https://x/a.ipa'},
        },
      });
      Future<UpdateResult> check(String m, int build, {String platform = 'android'}) =>
          UpdateChecker(platformKey: platform, fetch: (_) async => m).check(shopId: 's', currentVersion: '1.0.0', currentBuild: build);

      // Optional 16 on top of required 14.
      final opt = manifest(top: 14, android: 14);
      final r14 = (await check(opt, 14) as UpdateAvailable).info;
      expect((r14.build, r14.minBuild, r14.mandatory), (16, 14, false));
      final r13 = (await check(opt, 13) as UpdateAvailable).info;
      expect((r13.build, r13.requiredBuild, r13.mandatory), (16, 14, true));
      expect(await check(opt, 16), isA<UpToDate>());
      // Platform value first, then the top-level one.
      expect((await check(manifest(top: 14, android: 12), 13) as UpdateAvailable).info.mandatory, isFalse);
      expect((await check(manifest(top: 14, android: 12), 13, platform: 'ios') as UpdateAvailable).info.mandatory, isTrue);
      // Required release: min_build = build.
      expect((await check(manifest(top: 16, android: 16), 15) as UpdateAvailable).info.mandatory, isTrue);
      // Old manifest without min_build: as before, any newer build is required.
      final old = (await check(manifest(), 15) as UpdateAvailable).info;
      expect((old.minBuild, old.requiredBuild, old.mandatory), (16, 16, true));
      // Junk / above build: safe values.
      expect(minBuildOf(platformMin: 'x', topMin: null, build: 16), 16);
      expect(minBuildOf(platformMin: null, topMin: 99, build: 16), 16);
      expect(minBuildOf(platformMin: '14', topMin: 15, build: 16), 14);
      // Unknown running build: only a release that is itself required forces.
      expect(isRequiredUpdate(minBuild: 16, build: 16, currentBuild: 0), isTrue);
      expect(isRequiredUpdate(minBuild: 14, build: 16, currentBuild: 0), isFalse);
      expect(isRequiredUpdate(minBuild: 14, build: 16, currentBuild: 13), isTrue);
      expect(isRequiredUpdate(minBuild: 14, build: 16, currentBuild: 14), isFalse);
    });

    test('the published latest.json keeps forcing builds below each platform\'s min_build', () async {
      final today = File('distribution/dar_dahab/latest.json').readAsStringSync();
      final j = (jsonDecode(today) as Map).cast<String, Object?>();
      final platforms = (j['platforms'] as Map).cast<String, Object?>();
      for (final p in ['android', 'ios', 'windows']) {
        // A platform may lag behind (e.g. iOS still on an older build).
        final e = (platforms[p] as Map).cast<String, Object?>();
        final pubBuild = buildOf(e['build'] ?? j['build']);
        final minBuild = minBuildOf(platformMin: e['min_build'], topMin: j['min_build'], build: pubBuild);
        final c = UpdateChecker(platformKey: p, fetch: (_) async => today);
        final below = (await c.check(shopId: 's', currentVersion: '1.0.0', currentBuild: minBuild - 1) as UpdateAvailable).info;
        expect(below.mandatory, isTrue, reason: p);
        expect(forcedUpdateBlocks(below, graceActive: false), isTrue);
        expect(await c.check(shopId: 's', currentVersion: '1.0.0', currentBuild: pubBuild), isA<UpToDate>());
      }
    });

    test('build resolution', () {
      expect(buildOf(12), 12);
      expect(buildOf('12'), 12);
      expect(buildOf(null), 0);
      expect(resolveAppBuild('12'), 12);
      expect(resolveAppBuild('', fallback: 12), 12);
      expect(resolveAppBuild('x', fallback: 0), 0);
    });

    test('session id of a Supabase JWT (one registration per session)', () {
      String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      final jwt = '${b64({'alg': 'HS256'})}.${b64({'sub': 'u', 'session_id': 'abc-123'})}.sig';
      expect(sessionIdOf(jwt), 'abc-123');
      expect(sessionIdOf('nope'), isNull);
    });
  });

  // ---------------------------------------------------------------- B. version
  test('pubspec version is the released one or newer, with a build above 12', () {
    final pub = _pubspecVersion();
    expect(pub.build, greaterThan(12)); // builds count on from the 1.0.0 reset (12)
    // Never behind what is published (latest.json / SideStore source).
    final latest = (jsonDecode(File('distribution/dar_dahab/latest.json').readAsStringSync()) as Map).cast<String, Object?>();
    expect(buildOf(latest['build']), lessThanOrEqualTo(pub.build));
    expect(isNewerVersion(latest['version']! as String, pub.version), isFalse);
    // The in-code default (main() overrides it from the build) is a real
    // version that is not ahead of pubspec.
    final fallback = ProviderContainer().read(appVersionProvider);
    expect(fallback, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    expect(isNewerVersion(fallback, pub.version), isFalse);
    final src = (jsonDecode(File('distribution/dar_dahab/sidestore-source.json').readAsStringSync()) as Map).cast<String, Object?>();
    final versions = ((src['apps'] as List).first as Map)['versions'] as List;
    expect(versions, isNotEmpty);
    for (final v in versions) {
      expect(int.parse('${(v as Map)['buildVersion']}'), lessThanOrEqualTo(pub.build));
    }
  });

}

/// `version: X.Y.Z+N` of pubspec.yaml.
({String version, int build}) _pubspecVersion() {
  final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
  final m = RegExp(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)').firstMatch(line)!;
  return (version: m.group(1)!, build: int.parse(m.group(2)!));
}
