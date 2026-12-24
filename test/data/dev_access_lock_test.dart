import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

/// «قفل إذا انشال وصول المطوّر» (decision 2026-12-09): the developer's hub says
/// the developer was removed from the shop's Supabase → read-only.
class _Clock implements AppClock {
  _Clock(this.t);
  DateTime t;
  @override
  DateTime now() => t;
  void advance(Duration d) => t = t.add(d);
}

final _t0 = DateTime.utc(2026, 12, 9, 9);

Future<(WriteLock, _Clock, MemoryStore)> _lock({bool hub = true, MemoryStore? store, _Clock? clock}) async {
  final s = store ?? MemoryStore();
  final c = clock ?? _Clock(_t0);
  final l = WriteLock(store: s, clock: c, currentBuild: 13, hubEnabled: hub);
  await l.load();
  return (l, c, s);
}

void main() {
  test('message is the agreed Arabic text', () {
    expect(WriteLockReason.devAccess.messageAr, 'التطبيق للقراءة فقط — أُزيل وصول المطوّر إلى الخادم، تواصل مع المطوّر');
    expect(WriteLockReason.devAccess.code, 'locked_devAccess');
  });

  test('hub says locked → writes refused, survives a restart, unlocks when restored', () async {
    final (l, c, s) = await _lock();
    expect(l.reason, WriteLockReason.none);
    await l.markHub(locked: true);
    expect(l.reason, WriteLockReason.devAccess);
    expect(l.refusal()!.messageAr, WriteLock.devAccessMessageAr);
    expect(l.refusal(exempt: true), isNull, reason: 'the developer is never locked');

    final (again, _, _) = await _lock(store: s, clock: c);
    expect(again.reason, WriteLockReason.devAccess, reason: 'kept offline');

    await again.markHub(locked: false);
    expect(again.reason, WriteLockReason.none);
  });

  test('a developer grace («مهلة») does not bypass it', () async {
    final (l, _, _) = await _lock();
    await l.setGrace(_t0.add(const Duration(days: 30)));
    await l.markHub(locked: true);
    expect(l.reason, WriteLockReason.devAccess);
  });

  test('hub not answering for more than 10 days locks, even with a grace', () async {
    final (l, c, _) = await _lock();
    await l.setGrace(_t0.add(const Duration(days: 30)));
    c.advance(const Duration(days: 9));
    await l.markVerified(); // the shop's own server answers, the hub does not
    c.advance(const Duration(days: 1, minutes: 1));
    expect(l.reason, WriteLockReason.offline);
    await l.markHub(locked: false);
    expect(l.reason, WriteLockReason.none);
  });

  test('a shop without a hub is not affected', () async {
    final (l, c, _) = await _lock(hub: false);
    await l.markHub(locked: true);
    expect(l.reason, WriteLockReason.none);
    c.advance(const Duration(days: 9));
    expect(l.reason, WriteLockReason.none);
  });
}
