import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

void main() {
  test('queue survives restart and keeps order', () async {
    final store = MemoryStore();
    final q = SyncQueue(store);
    await q.enqueue('sales', 'upsert', {'id': 'a'});
    await q.enqueue('sales', 'upsert', {'id': 'b'});
    final q2 = SyncQueue(store);
    await q2.load();
    expect(q2.ops.map((o) => o.row['id']), ['a', 'b']);
    final c = await q2.enqueue('sales', 'delete', {'id': 'a'});
    expect(c.seq, 3);
  });

  test('network failure keeps the write; retry sends it', () async {
    final q = SyncQueue(MemoryStore());
    await q.enqueue('sales', 'upsert', {'id': 'a'});
    await q.enqueue('sales', 'upsert', {'id': 'b'});
    final sent = <Object?>[];
    var online = false;
    Future<void> send(SyncOp o) async {
      if (!online) throw Exception('offline');
      sent.add(o.row['id']);
    }

    await expectLater(q.flush(send), throwsException);
    expect(q.pending, 2);
    online = true;
    expect(await q.flush(send), 2);
    expect(sent, ['a', 'b']);
    expect(q.pending, 0);
  });

  test('rejected op is parked, not lost', () async {
    final q = SyncQueue(MemoryStore());
    await q.enqueue('purchases', 'upsert', {'id': 'x'});
    await q.enqueue('sales', 'upsert', {'id': 'y'});
    await q.flush((o) async {
      if (o.table == 'purchases') throw StateError('42501');
    }, isRejection: (e, _) => e is StateError);
    expect(q.pending, 0);
    expect(q.rejected.single.row['id'], 'x');
  });
}
