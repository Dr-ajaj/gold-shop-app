import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Reading only what changed (v169) against a small in-memory server: the
/// device must end up with exactly what a full read would give.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
  const shop = '00000000-0000-0000-0000-0000000000a0', uid = '00000000-0000-0000-0000-0000000000d1';
  const all = ['sales', 'sale_payments', 'purchases', 'customers', 'debt_payments', 'customer_debts', 'expenses', 'cash_closes', 'members',
    'scrap_purchases', 'workshops', 'workshop_moves', 'shop_orders', 'shop_settings', 'stock_opening', 'price_snapshots'];

  late Map<String, List<Map<String, Object?>>> tables;
  late List<String> tracked, reads;
  late int rev;
  late String scope;
  late List<String> open;
  late bool supported, refuseWrites, failSales;
  late List<(int, String, String)> log; // rev, table, id

  Map<String, Object?> sale(String id, {num weight = 2, String? deleted}) => {
        'id': id, 'shop_id': shop, 'date': '2026-12-25', 'karat': 21, 'price': 100, 'weight': weight, 'received_usd': 200, 'fee': 0, 'debt_usd': 0,
        'created_at': '2026-12-25T08:00:00Z', 'updated_at': null, 'deleted_at': deleted, 'returned_at': null, 'exchange_id': null, 'note': '',
      };
  Map<String, Object?> pay(String id, String saleId, num amount) =>
      {'id': id, 'shop_id': shop, 'sale_id': saleId, 'method': 'cash', 'currency': 'USD', 'amount': amount, 'rate': null, 'is_change': false};

  void put(String t, Map<String, Object?> row) {
    tables[t]!..removeWhere((r) => r['id'] == row['id'])..add(row);
    log.add((++rev, t == 'sale_payments' ? 'sales' : t, '${row[t == 'sale_payments' ? 'sale_id' : 'id']}'));
  }

  setUp(() {
    tables = {for (final t in all) t: []};
    tracked = [...all];
    reads = [];
    log = [];
    rev = 0;
    scope = 'owner 2026-12-25';
    open = ['workshop'];
    supported = true;
    refuseWrites = failSales = false;
    put('sales', sale('a'));
    put('sale_payments', pay('pa', 'a', 200));
    put('sales', sale('b'));
    put('customers', {'id': 'c1', 'shop_id': shop, 'name': 'أحمد', 'created_at': '2026-12-01T00:00:00Z'});
  });

  Future<SupabaseBackend> start() async {
    final client = sb.SupabaseClient(
      'http://localhost', 'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        http.Response r(Object? b, [int s = 200]) => http.Response(jsonEncode(b), s, headers: {'content-type': 'application/json; charset=utf-8'}, request: q);
        final path = q.url.path, name = path.split('/').last;
        if (path.endsWith('access_status')) return r({'device_state': 'ok', 'developer': false, 'member': {'shop_id': shop, 'role': 'owner', 'active': true}});
        if (path.endsWith('/user')) return r({'id': uid, 'aud': 'authenticated', 'email': 'o@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z'});
        if (name == 'sync_changes') {
          if (!supported) return r({'code': 'PGRST202', 'message': 'no function'}, 404);
          final since = (jsonDecode(q.body) as Map)['p_since'] as int?;
          final ids = <String, Set<String>>{};
          for (final (n, t, id) in log) {
            if (since != null && n > since) (ids[t] ??= {}).add(id);
          }
          return r({'rev': rev, 'full': since == null, 'scope': scope, 'tables': tracked, 'ids': {for (final e in ids.entries) e.key: [...e.value]}});
        }
        if (name == 'my_features') return r({'open': open, 'known': ['expenses', 'workshop']});
        if (path.contains('/rpc/')) return r(null);
        if (q.method != 'GET') return refuseWrites ? r({'code': '23514', 'message': 'no'}, 400) : r([], 201);
        reads.add(name);
        if (failSales && name == 'sales') return r({'code': '57014', 'message': 'timeout'}, 500);
        var rows = tables[name] ?? const [];
        for (final col in ['id', 'sale_id']) {
          final f = q.url.queryParametersAll[col] ?? const [];
          for (final x in f) {
            if (x.startsWith('in.')) {
              final want = x.substring(4, x.length - 1).replaceAll('"', '').split(',');
              rows = [for (final e in rows) if (want.contains(e[col])) e];
            } else if (x.startsWith('gt.')) {
              rows = [for (final e in rows) if ('${e[col]}'.compareTo(x.substring(3)) > 0) e];
            }
          }
        }
        return r(rows);
      }),
    );
    await client.auth.recoverSession(jsonEncode({
      'access_token': '${b64({'alg': 'HS256'})}.${b64({'sub': uid, 'exp': exp, 'session_id': 's1', 'aal': 'aal1'})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 86400, 'expires_at': exp,
      'user': {'id': uid, 'aud': 'authenticated', 'email': 'o@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z'},
    }));
    final b = await SupabaseBackend.open(client: client, store: MemoryStore(), appBuild: 42);
    addTearDown(client.dispose);
    b.shopId = shop;
    b.queue.user = uid;
    await b.engine.syncNow(); // before the role is known
    b.local.auth.publish(const AuthState(AuthStatus.signedIn, user: AppUser(id: uid, email: 'o@x.com', role: Role.owner)));
    await b.engine.syncNow();
    await b.engine.syncNow();
    expect(b.engine.current.lastError, isNull);
    expect(reads, contains('expenses'));
    reads.clear();
    return b;
  }

  test('quiet shop: a sync reads no table', () async {
    final b = await start();
    expect(b.local.salesT.keys, unorderedEquals(['a', 'b']));
    await b.engine.syncNow();
    expect(reads, isEmpty);
    expect(b.local.salesT, hasLength(2));
  });

  test('new, changed and vanished rows arrive; the rest stays', () async {
    final b = await start();
    put('sales', sale('n'));
    put('sale_payments', pay('pn', 'n', 50));
    put('sale_payments', pay('pa', 'a', 180));
    put('sales', sale('b', deleted: '2026-12-25T09:00:00Z'));
    tables['customers']!.clear();
    log.add((++rev, 'customers', 'c1'));
    await b.engine.syncNow();
    expect(reads, unorderedEquals(['sales', 'sale_payments', 'customers']));
    expect(b.local.salesT['n']!.payments.single.amount, 50);
    expect(b.local.salesT['a']!.payments.single.amount, 180);
    expect(b.local.salesT['b']!.deletedAt, isNotNull);
    expect(b.local.customersT, isEmpty);
    reads.clear();
    await b.engine.syncNow();
    expect(reads, isEmpty);
  });

  test('a read that failed half way is done again', () async {
    final b = await start();
    put('sales', sale('n'));
    failSales = true;
    await b.engine.syncNow();
    expect(b.local.salesT.containsKey('n'), isFalse);
    failSales = false;
    await b.engine.syncNow();
    expect(b.local.salesT.containsKey('n'), isTrue);
  });

  test('a refused write is replaced by what the server has', () async {
    final b = await start();
    refuseWrites = true;
    b.local.customersT.remove('c1');
    await b.queue.enqueue('customers', 'upsert', {'id': 'c1'});
    await b.engine.syncNow();
    expect(b.queue.rejected, hasLength(1));
    expect(b.local.customersT['c1']!.name, 'أحمد');
  });

  test('another role or day, a table without the trigger, an older server: read whole', () async {
    final b = await start();
    scope = 'owner 2026-12-26';
    await b.engine.syncNow();
    expect(reads, containsAll(['sales', 'members', 'workshops']));
    reads.clear();
    tracked.remove('expenses');
    await b.engine.syncNow();
    expect(reads, ['expenses']);
    reads.clear();
    supported = false;
    await b.engine.syncNow();
    await b.engine.syncNow();
    expect(reads.where((t) => t == 'customers'), hasLength(2));
  });

  test('Saudi app: a switch pressed in the hub shows at the next sync', () async {
    HomeShop.saudi = true;
    addTearDown(() => HomeShop.saudi = false);
    final b = await start();
    await b.refreshFeatures();
    await b.engine.syncNow();
    expect(b.local.features.isOpen('expenses'), isFalse);
    open = ['workshop', 'expenses'];
    scope = 'owner 2026-12-25 other tools';
    await b.engine.syncNow();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(b.local.features.isOpen('expenses'), isTrue);
    open = ['expenses'];
    scope = 'owner 2026-12-25 other tools again';
    await b.engine.syncNow();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(b.local.features.isOpen('workshop'), isFalse);
  });
}
