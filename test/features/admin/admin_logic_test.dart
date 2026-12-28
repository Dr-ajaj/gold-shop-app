import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/admin_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

class _Clock implements AppClock {
  _Clock(this.t);
  DateTime t;
  @override
  DateTime now() => t;
}

void main() {
  final now = DateTime(2026, 11, 30, 10);
  LicenseVerdict v(LicenseInfo l, {DateTime? checked}) => evaluateLicense(l, checkedAt: checked ?? now, now: now).verdict;

  group('evaluateLicense', () {
    test('permanent active is ok; suspended locks', () {
      expect(v(LicenseInfo.permanent), LicenseVerdict.ok);
      expect(v(const LicenseInfo(active: false)), LicenseVerdict.suspended);
      expect(LicenseVerdict.suspended.locked, isTrue);
      expect(v(const LicenseInfo(paused: true)), LicenseVerdict.paused);
      expect(LicenseVerdict.paused.locked, isTrue);
    });

    test('until: last day inclusive, banner from 6 days left, expired after', () {
      LicenseInfo u(String d) => LicenseInfo(type: LicenseType.until, until: d);
      expect(v(u('2026-12-07')), LicenseVerdict.ok); // 7 days left
      final soon = evaluateLicense(u('2026-12-06'), checkedAt: now, now: now);
      expect(soon.verdict, LicenseVerdict.expiringSoon);
      expect(soon.daysLeft, 6);
      expect(evaluateLicense(u('2026-11-30'), checkedAt: now, now: now).daysLeft, 0);
      expect(v(u('2026-11-30')), LicenseVerdict.expiringSoon); // today is the last day
      expect(v(u('2026-11-29')), LicenseVerdict.expired);
      expect(v(const LicenseInfo(type: LicenseType.until)), LicenseVerdict.expired); // no date
    });

    test('offline grace of 10 days; known suspension stays locked offline', () {
      expect(v(LicenseInfo.permanent, checked: now.subtract(const Duration(days: 9, hours: 23))), LicenseVerdict.ok);
      expect(v(LicenseInfo.permanent, checked: now.subtract(const Duration(days: 10, minutes: 1))), LicenseVerdict.needsCheck);
      expect(evaluateLicense(null, checkedAt: null, now: now).verdict, LicenseVerdict.needsCheck);
      expect(v(const LicenseInfo(active: false), checked: now.subtract(const Duration(days: 10))), LicenseVerdict.suspended);
    });
  });

  test('license / access / event json', () {
    final l = LicenseInfo.fromJson({'type': 'until', 'until': '2026-12-31', 'active': false, 'note': 'x', 'members_used': 3});
    expect(l.type, LicenseType.until);
    expect(l.until, '2026-12-31');
    expect(l.membersUsed, 3);
    expect(LicenseInfo.fromJson(l.toJson()), l);

    // «حول التطبيق»: the copy's kind (v194 sends shops.plan with the license).
    final trial = LicenseInfo.fromJson({'type': 'until', 'until': '2027-01-04', 'plan': 'trial'});
    expect(trial.plan, 'trial');
    expect(LicenseInfo.fromJson(trial.toJson()), trial);
    expect(trial.copyKindAr, 'تجريبية');
    expect(LicenseInfo.fromJson({'type': 'until', 'until': '2027-01-28', 'plan': 'basic'}).copyKindAr, 'مدفوعة شهرية');
    expect(LicenseInfo.fromJson({'type': 'permanent', 'plan': 'full'}).copyKindAr, 'مدفوعة دائمة');
    expect(LicenseInfo.permanent.copyKindAr, 'مدفوعة دائمة'); // an older server: no plan

    final a = AccessStatus.fromJson({
      'developer': false,
      'today': '2026-11-30',
      'member': {'id': 'm1', 'shop_id': 's1', 'email': 'a@x.com', 'role': 'sales', 'active': true, 'blocked_by_developer': true, 'blocked_reason': 'r', 'access_until': '2026-12-01'},
      'license': {'type': 'permanent', 'active': true},
    });
    expect(a.shopId, 's1');
    expect(a.blocked, isTrue);
    expect(a.member!.blockedReason, 'r');
    expect(a.member!.accessUntil, '2026-12-01');
    expect(a.today, '2026-11-30');
    expect(a.license, LicenseInfo.permanent);

    final e = AuthEvent.fromRow({'id': 'e', 'at': '2026-11-30T08:00:00Z', 'email': 'a@x.com', 'provider': 'google', 'outcome': 'denied_not_member', 'detail': 'access_expired'});
    expect(e.outcome.denied, isTrue);
    expect(e.outcomeAr, 'مرفوض — انتهت الصلاحية');
    expect(e.providerAr, 'Google');
  });

  test('member access date and json round trip', () {
    const m = Member(id: 'm', email: 'a@x.com', role: Role.sales, accessUntil: '2026-11-29', blockedByDeveloper: true);
    expect(m.expiredOn('2026-11-30'), isTrue);
    expect(m.expiredOn('2026-11-29'), isFalse);
    expect(m.copyWith(accessUntil: () => null).accessUntil, isNull);
    final r = Member.fromRow(m.toJson());
    expect(r.accessUntil, '2026-11-29');
    expect(r.blockedByDeveloper, isTrue);
  });

  test('auth event filter', () {
    final ok = AuthEvent(id: '1', at: now.subtract(const Duration(days: 2)), email: 'Sam@x.com', provider: 'email', outcome: AuthOutcome.success);
    final bad = AuthEvent(id: '2', at: now.subtract(const Duration(days: 10)), email: 'z@x.com', provider: 'email', outcome: AuthOutcome.blocked);
    expect(const AuthEventFilter(deniedOnly: true).matches(ok, now), isFalse);
    expect(const AuthEventFilter(deniedOnly: true).matches(bad, now), isTrue);
    expect(const AuthEventFilter(successOnly: true).matches(bad, now), isFalse);
    expect(const AuthEventFilter(email: 'sam').matches(ok, now), isTrue);
    expect(const AuthEventFilter(sinceDays: 7).matches(bad, now), isFalse);
  });

  test('redirects: developer only reaches the panel; blocked/expired go to login', () {
    const dev = AuthState(AuthStatus.developer, user: AppUser(id: 'd', email: 'd', role: Role.viewer, isDeveloper: true));
    expect(authRedirect(dev, '/main'), '/admin');
    expect(authRedirect(dev, '/admin'), isNull);
    expect(authRedirect(const AuthState(AuthStatus.blocked), '/main'), '/login');
    expect(authRedirect(const AuthState(AuthStatus.expired), '/settings'), '/login');
    expect(authRedirect(const AuthState(AuthStatus.notMember), '/main'), '/login');
    const owner = AuthState(AuthStatus.signedIn, user: AppUser(id: 'o', email: 'o', role: Role.owner));
    expect(authRedirect(owner, '/admin'), '/main');
  });

  test('supabase license cache: first start starts the grace, remember persists', () async {
    final store = MemoryStore();
    final clock = _Clock(now);
    var rechecks = 0;
    final s = SupabaseLicenseService(store: store, clock: clock, recheck: () async => rechecks++);
    await s.load();
    expect(s.current.check(now).verdict, LicenseVerdict.ok);
    clock.t = now.add(const Duration(days: 11));
    expect(s.current.check(clock.t).verdict, LicenseVerdict.needsCheck);
    await s.remember(const LicenseInfo(active: false));
    await s.refresh();
    expect(rechecks, 1);
    final again = SupabaseLicenseService(store: store, clock: clock, recheck: () async {});
    await again.load();
    expect(again.current.info!.active, isFalse);
    expect(again.current.check(clock.t).verdict, LicenseVerdict.suspended);
  });

  group('fake backend rules', () {
    test('developer signs in to the panel only; event recorded', () async {
      final f = FakeBackend();
      final u = await f.auth.signInWithEmail('dev@dardahab.local', 'x');
      expect(u.isDeveloper, isTrue);
      expect(f.auth.current.status, AuthStatus.developer);
      expect(f.authEventsT.first.developer, isTrue);
      expect(await f.admin.shops(), hasLength(1));
    });

    test('admin repo refuses non-developers', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      expect(() => f.admin.shops(), throwsA(isA<DataException>()));
      expect(() => f.admin.setBlocked('x', blocked: true), throwsA(isA<DataException>()));
    });

    test('blocked member: denied, logged, owner cannot undo', () async {
      final f = FakeBackend();
      f.auth.signInAsDeveloper();
      final samer = f.membersT.values.firstWhere((m) => m.email == 'samer@dardahab.com');
      await f.admin.setBlocked(samer.id, blocked: true, reason: 'تجربة');
      await f.auth.signOut();

      await expectLater(f.auth.signInWithEmail('samer@dardahab.com', 'x'), throwsA(isA<AuthException>().having((e) => e.kind, 'kind', AuthErrorKind.blocked)));
      expect(f.auth.current.status, AuthStatus.blocked);
      expect(f.auth.current.reason, 'تجربة');
      expect(f.authEventsT.first.outcome, AuthOutcome.blocked);

      f.auth.signInAs(Role.owner);
      final blocked = f.membersT[samer.id]!;
      final unblocked = Member(id: blocked.id, email: blocked.email, role: blocked.role, userId: blocked.userId, active: true);
      expect(() => f.members.update(unblocked), throwsA(isA<DataException>()));
      expect(f.membersT[samer.id]!.blockedByDeveloper, isTrue);
    });

    test('owners cannot grant owner or invite the developer', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      expect(() => f.members.invite(email: 'n@x.com', role: Role.owner), throwsA(isA<DataException>()));
      expect(() => f.members.invite(email: 'dev@dardahab.local', role: Role.manager), throwsA(isA<DataException>()));
      final m = await f.members.invite(email: 'n@x.com', role: Role.sales, accessUntil: '2026-12-31');
      expect(m.accessUntil, '2026-12-31');
      expect(() => f.members.update(m.copyWith(role: Role.owner)), throwsA(isA<DataException>()));
    });

    test('expired access: «انتهت صلاحيتك بالمحل»', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      final m = await f.members.invite(email: 'old@x.com', role: Role.sales, accessUntil: '2026-11-04'); // demo today 11-05
      expect(m.expiredOn(f.clock.today()), isTrue);
      await f.auth.signOut();
      await expectLater(f.auth.signInWithEmail('old@x.com', 'x'), throwsA(isA<AuthException>().having((e) => e.messageAr, 'msg', accessExpiredAr)));
      expect(f.auth.current.status, AuthStatus.expired);
      expect(f.authEventsT.first.outcomeAr, 'مرفوض — انتهت الصلاحية');
    });

    test('developer confirms an e-mail and the invite links', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      final m = await f.members.invite(email: 'new@x.com', role: Role.sales);
      f.auth.signInAsDeveloper();
      f.admin.unconfirmed.add(const UnconfirmedUser(id: 'u-new', email: 'new@x.com', createdAt: null, memberShopId: 'shop-demo'));
      expect((await f.admin.unconfirmedUsers()).single.invited, isTrue);
      await f.admin.confirmEmail('NEW@x.com');
      expect(f.membersT[m.id]!.userId, 'u-new');
      expect(await f.admin.unconfirmedUsers(), isEmpty);
    });

    test('license set by the developer reaches the license service', () async {
      final f = FakeBackend();
      f.auth.signInAsDeveloper();
      await f.admin.setLicense(FakeAdminRepository.shopId, const LicenseInfo(type: LicenseType.until, until: '2026-11-10', note: 'x'));
      expect(f.license.current.info!.until, '2026-11-10');
      await f.admin.setLicense(FakeAdminRepository.shopId, const LicenseInfo(until: '2026-11-10'));
      expect(f.license.current.info!.until, isNull); // permanent drops the date
    });
  });
}
