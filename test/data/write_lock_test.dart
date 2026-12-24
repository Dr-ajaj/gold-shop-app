import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';

class _Clock implements AppClock {
  _Clock(this.t);
  DateTime t;
  @override
  DateTime now() => t;
  void advance(Duration d) => t = t.add(d);
}

final _t0 = DateTime.utc(2026, 12, 2, 9);

Future<(WriteLock, _Clock, MemoryStore)> _lock({int build = 13, MemoryStore? store, _Clock? clock}) async {
  final s = store ?? MemoryStore();
  final c = clock ?? _Clock(_t0);
  final l = WriteLock(store: s, clock: c, currentBuild: build);
  await l.load();
  return (l, c, s);
}

const _newer = UpdateAvailable(UpdateInfo(version: '1.3.0', build: 14));

void main() {
  test('messages are the agreed Arabic texts', () {
    expect(WriteLockReason.offline.messageAr, 'لا يوجد اتصال منذ أكثر من 10 أيام — اتصل بالإنترنت لتتمكن من التسجيل');
    expect(WriteLockReason.outdated.messageAr, 'يتوفر إصدار أحدث — حدّث التطبيق لتتمكن من التسجيل');
  });

  test('first start counts as verified (no instant lock after updating)', () async {
    final (l, _, s) = await _lock();
    expect(l.lastVerifiedAt, _t0);
    expect(l.reason, WriteLockReason.none);
    expect(s.data['write_lock'], contains('verified_at'));
  });

  test('locks after 10 days without a verification', () async {
    final (l, c, _) = await _lock();
    c.advance(const Duration(hours: 239, minutes: 59));
    expect(l.locked, isFalse);
    c.advance(const Duration(hours: 1));
    expect(l.reason, WriteLockReason.offline);
    expect(l.refusal()!.code, 'locked_offline');
    expect(l.refusal()!.messageAr, WriteLock.offlineMessageAr);
  });

  test('device clock rolled back more than 1 hour locks', () async {
    final (l, c, _) = await _lock();
    c.t = _t0.subtract(const Duration(minutes: 50));
    expect(l.locked, isFalse, reason: 'small drift is tolerated');
    c.t = _t0.subtract(const Duration(hours: 2));
    expect(l.reason, WriteLockReason.clockRolledBack);
    expect(l.refusal()!.messageAr, WriteLock.clockMessageAr);
  });

  test('a newer build seen in latest.json stays locked offline, until this app is updated', () async {
    final (l, c, s) = await _lock();
    await l.noteUpdateResult(_newer);
    expect(l.reason, WriteLockReason.outdated);
    expect(l.refusal()!.messageAr, WriteLock.outdatedMessageAr);

    // Restart offline (the check fails): still locked, and the lock wins over freshness.
    final (again, _, _) = await _lock(store: s, clock: c);
    await again.noteUpdateResult(const UpdateUnknown('offline'));
    expect(again.requiredBuildSeen, 14);
    expect(again.reason, WriteLockReason.outdated);

    // Updated app (build 14) on the same data: unlocked.
    final (updated, _, _) = await _lock(build: 14, store: s, clock: c);
    expect(updated.reason, WriteLockReason.none);
  });

  test('only a REQUIRED build (min_build) locks; an optional newer build verifies', () async {
    final (l, c, s) = await _lock();
    c.advance(const Duration(days: 11));
    expect(l.reason, WriteLockReason.offline);
    // Optional release 14 (min_build 13 = this build): no lock, counts as verified.
    await l.noteUpdateResult(const UpdateAvailable(UpdateInfo(version: '1.3.0', build: 14, minBuild: 13, mandatory: false)));
    expect(l.requiredBuildSeen, 0);
    expect(l.reason, WriteLockReason.none);
    expect(l.lastVerifiedAt, c.t);
    // Required: locks until min_build (15), not the newest build (16).
    await l.noteUpdateResult(const UpdateAvailable(UpdateInfo(version: '1.4.0', build: 16, minBuild: 15)));
    expect(l.requiredBuildSeen, 15);
    expect(l.reason, WriteLockReason.outdated);
    expect(s.data['write_lock'], contains('"required_build":15'));
    final (b15, _, _) = await _lock(build: 15, store: s, clock: c);
    expect(b15.reason, WriteLockReason.none, reason: 'build 15 meets min_build although 16 exists');
    // Old manifest (no min_build → its build is required) still locks as before.
    final (old, _, _) = await _lock();
    await old.noteUpdateResult(const UpdateAvailable(UpdateInfo(version: '1.3.0', build: 14)));
    expect(old.requiredBuildSeen, 14);
  });

  test('a lock saved by an older app (newer_build) is read as the required build', () async {
    final s = MemoryStore();
    await s.write('write_lock', '{"verified_at":"${_t0.toIso8601String()}","newer_build":14,"grace_until":null}');
    final (l, c, _) = await _lock(store: s);
    expect(l.requiredBuildSeen, 14);
    expect(l.reason, WriteLockReason.outdated);
    final (updated, _, _) = await _lock(build: 14, store: s, clock: c);
    expect(updated.reason, WriteLockReason.none);
  });

  test('server GS426 locks like a newer build and persists', () async {
    final (l, c, s) = await _lock();
    await l.markUpdateRequired();
    expect(l.requiredBuildSeen, 14);
    expect(l.reason, WriteLockReason.outdated);
    await l.markVerified(); // a later sync round-trip does not lift it
    expect(l.reason, WriteLockReason.outdated);
    final (restarted, _, _) = await _lock(store: s, clock: c);
    expect(restarted.reason, WriteLockReason.outdated);
    final (updated, _, _) = await _lock(build: 14, store: s, clock: c);
    expect(updated.locked, isFalse);
  });

  test('unlocks after a successful verification / up-to-date check', () async {
    final (l, c, _) = await _lock();
    c.advance(const Duration(days: 11));
    expect(l.reason, WriteLockReason.offline);
    final seen = <WriteLockReason>[];
    final sub = l.watch().listen(seen.add);
    await Future<void>.delayed(Duration.zero);
    await l.markVerified();
    expect(l.reason, WriteLockReason.none);

    c.advance(const Duration(days: 11));
    expect(l.reason, WriteLockReason.offline);
    await l.noteUpdateResult(const UpToDate('1.2.9'));
    expect(l.reason, WriteLockReason.none);
    expect(l.lastVerifiedAt, c.t);
    // A failed check is not a verification.
    c.advance(const Duration(days: 11));
    await l.noteUpdateResult(const UpdateUnknown('offline'));
    expect(l.reason, WriteLockReason.offline);
    await sub.cancel();
    expect(seen, [WriteLockReason.offline, WriteLockReason.none, WriteLockReason.none]); // each unlock is announced
  });

  test('developer grace extends the offline limit and relaxes the newer-build lock', () async {
    final (l, c, s) = await _lock();
    await l.setGrace(_t0.add(const Duration(days: 14)));
    await l.markUpdateRequired();
    c.advance(const Duration(days: 12));
    expect(l.reason, WriteLockReason.none);
    final (restarted, _, _) = await _lock(store: s, clock: c);
    expect(restarted.graceUntil, _t0.add(const Duration(days: 14)));
    expect(restarted.reason, WriteLockReason.none);
    c.advance(const Duration(days: 3)); // grace over
    expect(restarted.reason, WriteLockReason.outdated);
    await restarted.setGrace(null);
    final (_, _, _) = await _lock(store: s, clock: c);
    expect(restarted.graceUntil, isNull);
  });

  test('grace extends the license offline lock, not with a rolled-back clock', () async {
    final now = _t0.add(const Duration(days: 12));
    expect(evaluateLicense(LicenseInfo.permanent, checkedAt: _t0, now: now).verdict, LicenseVerdict.needsCheck);
    expect(evaluateLicense(LicenseInfo.permanent, checkedAt: _t0, now: now, graceUntil: _t0.add(const Duration(days: 14))).verdict, LicenseVerdict.ok);
    expect(evaluateLicense(LicenseInfo.permanent, checkedAt: _t0, now: _t0.add(const Duration(days: 15)), graceUntil: _t0.add(const Duration(days: 14))).verdict,
        LicenseVerdict.needsCheck);
    // Suspension still wins.
    expect(evaluateLicense(const LicenseInfo(active: false), checkedAt: _t0, now: now, graceUntil: _t0.add(const Duration(days: 14))).verdict,
        LicenseVerdict.suspended);

    final (l, c, _) = await _lock();
    await l.setGrace(_t0.add(const Duration(days: 14)));
    c.advance(const Duration(days: 12));
    expect(l.graceActive, isTrue);
    expect(l.activeGraceUntil, _t0.add(const Duration(days: 14)));
    c.t = _t0.subtract(const Duration(hours: 2)); // clock rolled back
    expect(l.graceActive, isFalse);
    expect(l.reason, WriteLockReason.clockRolledBack);
  });

  group('FakeBackend.require is the choke point', () {
    Future<(FakeBackend, SyncQueue, MemoryStore)> locked({Role role = Role.owner}) async {
      final store = MemoryStore();
      final q = SyncQueue(store);
      final b = FakeBackend(signedInAs: role);
      final (l, c, _) = await _lock();
      c.advance(const Duration(days: 11));
      b.writeLock = l;
      b.writeHook = (t, k, r) => q.enqueue(t, k, r);
      return (b, q, store);
    }

    test('every write is refused before the cache and the queue are touched', () async {
      final (b, q, store) = await locked();
      final sales = b.salesT.length, purchases = b.purchasesT.length, customers = b.customersT.length;
      final expenses = b.expensesT.length, closes = b.closesT.length, members = b.membersT.length;
      final opening = Map.of(b.openingT), settings = b.settingsV;
      final cust = b.customersT.values.first;
      final sale = b.salesT.values.first;
      final writes = <String, Future<Object?> Function()>{
        'sale': () => b.sales.add(Sale.create(date: '2026-11-05', karat: 21, price: 100, weight: 1,
            payments: const [PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 100)])),
        'sale edit': () => b.sales.update(sale.copyWith(note: 'x')),
        'sale delete': () => b.sales.delete(sale.id),
        'purchase': () => b.purchases.add(Purchase.create(date: '2026-11-05', karat: 21, price: 90, weight: 1)),
        'customer': () => b.customers.add(Customer.create(name: 'زبون')),
        'customer delete': () => b.customers.deleteWithRecords(cust.id),
        'debt': () => b.customers.addDebt(CustomerDebt.create(customerId: cust.id, date: '2026-11-05', amountUsd: 5)),
        'debt payment': () => b.customers.addDebtPayment(DebtPayment.create(customerId: cust.id, amount: 5)),
        'expense': () => b.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5)),
        'cash close': () => b.cashCloses.add(CashClose.create(date: '2026-11-05', expected: const {'usd': 1}, counted: const {'usd': 1})),
        'stock': () => b.stock.setOpening(21, 999),
        'settings': () => b.settings.save(settings.copyWith(autoRefresh: !settings.autoRefresh)),
        'prices': () => b.prices.setManual(fx: const FxRate(buy: 1, sell: 1)),
        'snapshot': () => b.priceSnapshots.add(PriceSnapshot(id: 'p1', takenAt: DateTime.now(), source: PriceSourceKind.manual)),
        'member': () => b.members.invite(email: 'new@x.com', role: Role.viewer),
      };
      for (final e in writes.entries) {
        await expectLater(e.value(), throwsA(isA<DataException>().having((x) => x.code, 'code', 'locked_offline')
            .having((x) => x.messageAr, 'message', WriteLock.offlineMessageAr)), reason: e.key);
      }
      expect(q.pending, 0);
      expect(store.data.containsKey('sync_queue'), isFalse);
      expect([b.salesT.length, b.purchasesT.length, b.customersT.length, b.expensesT.length, b.closesT.length, b.membersT.length],
          [sales, purchases, customers, expenses, closes, members]);
      expect(b.openingT, opening);
      expect(b.settingsV, same(settings));
      // Reads keep working.
      expect(await b.sales.watchSales().first, isNotEmpty);
    });

    test('writes go through again once verified', () async {
      final (b, q, _) = await locked();
      await b.writeLock!.markVerified();
      await b.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5));
      await Future<void>.delayed(Duration.zero);
      expect(q.pending, 1);
    });

    test('the developer is exempt', () async {
      final (b, q, _) = await locked();
      b.auth.publish(const AuthState(AuthStatus.signedIn,
          user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true)));
      await b.supportAccess.set(true); // the owner allowed «الدعم الفني» (else hidden: no developer writes)
      await b.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5));
      await Future<void>.delayed(Duration.zero);
      expect(q.pending, 1);
      expect(b.writeLock!.refusal(exempt: true), isNull);
    });
  });

  test('«مهلة» is developer-only and reaches the lock', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final (l, _, _) = await _lock();
    b.writeLock = l;
    await expectLater(b.admin.setLockGrace(FakeAdminRepository.shopId, _t0.add(const Duration(days: 3))), throwsA(isA<DataException>()));
    b.auth.signInAsDeveloper();
    final until = _t0.add(const Duration(days: 3));
    final r = await b.admin.setLockGrace(FakeAdminRepository.shopId, until);
    expect(r.lockGraceUntil, until);
    expect(l.graceUntil, until);
    expect((await b.admin.setLockGrace(FakeAdminRepository.shopId, null)).lockGraceUntil, isNull);
    expect(l.graceUntil, isNull);
  });

  test('access_status / admin json carry lock_grace_until', () {
    final a = AccessStatus.fromJson({'developer': false, 'lock_grace_until': '2026-12-05T09:00:00+00:00'});
    expect(a.lockGraceUntil, DateTime.utc(2026, 12, 5, 9));
    expect(AccessStatus.fromJson(const {}).lockGraceUntil, isNull);
    final s = ShopLicense.fromJson({'shop_id': 's', 'lock_grace_until': '2026-12-05T09:00:00Z'});
    expect(s.lockGraceUntil, DateTime.utc(2026, 12, 5, 9));
  });
}
