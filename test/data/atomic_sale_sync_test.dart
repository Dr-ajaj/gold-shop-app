import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_errors.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Sending sales (v166) against a scripted server: whole or not at all, a
/// stale edit is refused and told, a stuck write lets the rest through.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
  const shop = '00000000-0000-0000-0000-0000000000a0', uid = '00000000-0000-0000-0000-0000000000d1';

  late List<String> calls;
  late List<Map<String, Object?>> saved;
  // Answer to save_records / to writes of a table: null = accepted.
  Map<String, Object?>? refuse;
  final refuseTable = <String, String>{};

  setUp(() {
    calls = [];
    saved = [];
    refuse = null;
    refuseTable.clear();
  });

  Future<SupabaseBackend> start(MemoryStore store) async {
    final client = sb.SupabaseClient(
      'http://localhost', 'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        http.Response r(Object? b, [int s = 200]) => http.Response(jsonEncode(b), s, headers: {'content-type': 'application/json'}, request: q);
        final path = q.url.path, name = path.split('/').last;
        if (path.endsWith('access_status')) return r({'device_state': 'ok', 'developer': false, 'member': {'shop_id': shop, 'role': 'owner', 'active': true}});
        if (path.endsWith('/user')) return r({'id': uid, 'aud': 'authenticated', 'email': 'o@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z'});
        if (name == 'save_records') {
          final body = (jsonDecode(q.body) as Map).cast<String, Object?>();
          saved.add(body);
          if (refuse != null) return r(refuse, refuse!['code'] == 'PGRST202' ? 404 : 400);
          return r({for (final s in body['p_sales'] as List) '${((s as Map)['row'] as Map)['id']}': 'T${saved.length}'});
        }
        if (path.contains('/rpc/')) return r(null);
        if (q.method == 'GET') return r([]);
        calls.add('${q.method} $name');
        final code = refuseTable[name];
        return code == null ? r([], 201) : r({'code': code, 'message': 'no'}, 400);
      }),
    );
    await client.auth.recoverSession(jsonEncode({
      'access_token': '${b64({'alg': 'HS256'})}.${b64({'sub': uid, 'exp': exp, 'session_id': 's1', 'aal': 'aal1'})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 86400, 'expires_at': exp,
      'user': {'id': uid, 'aud': 'authenticated', 'email': 'o@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z'},
    }));
    final b = await SupabaseBackend.open(client: client, store: store, appBuild: 42);
    addTearDown(client.dispose);
    b.shopId = shop;
    b.queue.user = uid;
    return b;
  }

  Map<String, Object?> saleJson(String id) => Sale.create(
        date: '2026-12-25', karat: 21, price: 100, weight: 2,
        payments: const [PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 200)],
      ).toJson()..['id'] = id;

  Future<void> send(SupabaseBackend b) async {
    await b.engine.syncNow();
    await b.engine.syncNow();
  }

  test('a basket goes in one call, with its payments', () async {
    final b = await start(MemoryStore());
    await b.queue.enqueue('sales', 'records', {'sales': [saleJson('a'), saleJson('b')], 'purchases': <Object?>[]});
    await send(b);
    expect(saved, hasLength(1));
    final sales = saved.single['p_sales'] as List;
    expect(sales, hasLength(2));
    expect((sales.first as Map)['payments'], hasLength(1));
    expect(b.queue.pending, 0);
    expect(calls, isEmpty);
  });

  test('a server without v166 still gets the sale the old way', () async {
    refuse = {'code': 'PGRST202', 'message': 'no function'};
    final b = await start(MemoryStore());
    await b.queue.enqueue('sales', 'sale', saleJson('a'));
    await send(b);
    expect(calls, ['POST sales', 'DELETE sale_payments', 'POST sale_payments']);
    expect(b.queue.pending, 0);
  });

  test('a stale edit is refused, told, and does not stop the rest', () async {
    refuse = {'code': 'GS411', 'message': 'stale'};
    final b = await start(MemoryStore());
    final notes = <String>[];
    b.engine.notices.listen(notes.add);
    await b.queue.enqueue('sales', 'sale', {...saleJson('a'), 'base': 'T0'});
    await b.queue.enqueue('expenses', 'upsert', {'id': 'e'});
    await send(b);
    expect((saved.first['p_sales'] as List).first, containsPair('base', 'T0'));
    expect(b.queue.rejected.single.row['id'], 'a');
    expect(calls, ['POST expenses']);
    expect(notes.single, contains('من جهاز آخر'));
  });

  test('an unplanned answer is tried three times, then the rest goes on', () async {
    refuseTable['purchases'] = '22P02';
    final b = await start(MemoryStore());
    await b.queue.enqueue('purchases', 'upsert', {'id': 'p'});
    await b.queue.enqueue('expenses', 'upsert', {'id': 'e'});
    for (var i = 0; i < 4; i++) {
      await b.engine.syncNow();
    }
    expect(calls.where((c) => c == 'POST purchases'), hasLength(syncUnknownTries));
    expect(b.queue.rejected.single.row['id'], 'p');
    expect(calls.last, 'POST expenses');
  });

  test('writes of another account wait and are never sent under this one', () async {
    final b = await start(MemoryStore());
    b.queue.user = 'someone-else';
    await b.queue.enqueue('expenses', 'upsert', {'id': 'x'});
    b.queue.user = uid;
    await b.queue.enqueue('expenses', 'upsert', {'id': 'y'});
    await send(b);
    expect(calls, ['POST expenses']);
    expect(b.queue.pending, 0);
    expect(b.queue.ops.single.row['id'], 'x');
  });

  test('no connection: nothing is parked', () {
    expect(syncFailOf(Exception('offline')), SyncFail.wait);
    for (final c in ['GS426', '40001', '503', 'PGRST301', '57014', '']) {
      expect(syncFailOf(sb.PostgrestException(message: '', code: c)), SyncFail.wait, reason: c);
    }
  });

  test('a later queued edit starts from the version just accepted', () async {
    final q = SyncQueue(MemoryStore());
    await q.enqueue('sales', 'sale', {'id': 'a', 'base': 'T0'});
    q.rebase('a', 'T1');
    expect(q.ops.single.row['base'], 'T1');
  });
}
