/// A real local Postgres behind a small stand-in for Supabase's web address,
/// for the tests that need the server's own rules.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/backup/backup_vault_base.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Each test file runs in its own process: its own database.
final drillDb = 'gold_drill_$pid';
const drillOwner = '00000000-0000-0000-0000-0000000000a1';
const drillSeller = '00000000-0000-0000-0000-0000000000c1';
const sellerSession = '10000000-0000-0000-0000-0000000000c1';
const drillSession = '10000000-0000-0000-0000-0000000000a1';

/// Why the test is skipped; null = there is a Postgres.
final noPostgres = Platform.environment['PGHOST'] == null ? 'no local Postgres' : null;

Future<(int, String, String)> psql(String sql, {String? db}) async {
  final p = await Process.start('psql', ['-v', 'ON_ERROR_STOP=1', '-v', 'VERBOSITY=verbose', '-qAt', '-d', db ?? drillDb, '-f', '-']);
  final out = p.stdout.transform(utf8.decoder).join(), err = p.stderr.transform(utf8.decoder).join();
  p.stdin.add(utf8.encode(sql));
  await p.stdin.close();
  return (await p.exitCode, await out, await err);
}

Future<String> sql(String s, {String? db}) async {
  final (code, out, err) = await psql(s, db: db);
  if (code != 0) fail(err.length > 3000 ? err.substring(err.length - 3000) : err);
  return out.trim();
}

String quoted(Object? v) => v == null ? 'null' : "'${(v is String ? v : jsonEncode(v)).replaceAll("'", "''")}'";

/// PostgREST in miniature: reads, rpc calls and writes, as the one signed in.
class PgServer {
  PgServer({this.user = drillOwner, this.email = 'owner@shop.co', this.session = drillSession});
  final String user, email, session;
  final calls = <http.Request>[];

  Future<http.Response> handle(http.Request r) async {
    calls.add(r);
    http.Response send(String body, [int s = 200]) => http.Response.bytes(utf8.encode(body), s, headers: {'content-type': 'application/json; charset=utf-8'}, request: r);
    final path = r.url.pathSegments;
    if (path.first == 'storage') return send('{"Key":"x","Id":"x"}');
    if (path.first != 'rest') return send('{}');
    final String body;
    if (path[2] == 'rpc') {
      final sent = r.body.isEmpty ? null : jsonDecode(r.body);
      final args = sent is Map ? sent.cast<String, Object?>() : const <String, Object?>{};
      body = 'select to_json(public.${path[3]}(${[for (final e in args.entries) '${e.key} => ${quoted(e.value)}'].join(', ')}));';
    } else if (r.method == 'GET') {
      final where = <String>[], p = {...r.url.queryParameters};
      final order = p.remove('order')?.split('.'), limit = p.remove('limit');
      p.remove('select');
      p.remove('offset');
      for (final e in p.entries) {
        final dot = e.value.indexOf('.'), op = e.value.substring(0, dot);
        if (op == 'in') {
          final list = e.value.substring(dot + 2, e.value.length - 1).replaceAll('"', '').split(',');
          where.add('${e.key} in (${list.map(quoted).join(', ')})');
          continue;
        }
        where.add('${e.key} ${op == 'eq' ? '=' : op == 'gt' ? '>' : throw StateError('filter $op')} ${quoted(e.value.substring(dot + 1))}');
      }
      body = 'select coalesce(json_agg(x), \'[]\') from (select * from public.${path[2]}${where.isEmpty ? '' : ' where ${where.join(' and ')}'}'
          '${order == null ? '' : ' order by ${order[0]} ${order[1]}'}${limit == null ? '' : ' limit $limit'}) x;';
    } else if (r.method == 'POST') {
      final sent = jsonDecode(r.body), rows = [for (final x in sent is List ? sent : [sent]) (x as Map).cast<String, Object?>()];
      if (rows.isEmpty) return send('', 201);
      final cols = {for (final x in rows) ...x.keys}.toList(), t = 'public.${path[2]}', key = r.url.queryParameters['on_conflict'] ?? 'id';
      final prefer = r.headers['Prefer'] ?? r.headers['prefer'] ?? '';
      final conflict = prefer.contains('merge-duplicates')
          ? ' on conflict ($key) do update set ${[for (final c in cols) '$c = excluded.$c'].join(', ')}'
          : prefer.contains('ignore-duplicates') ? ' on conflict ($key) do nothing' : '';
      body = 'insert into $t (${cols.join(', ')}) select ${cols.join(', ')} from json_populate_recordset(null::$t, ${quoted(rows)}::json)$conflict;';
      return _run(body, (_) => send('', 201), send);
    } else {
      return send('', 201);
    }
    return _run(body, (out) => send(out.trim().isEmpty ? 'null' : out.trim()), send);
  }

  Future<http.Response> _run(String body, http.Response Function(String) ok, http.Response Function(String, [int]) send) async {
    final claims = jsonEncode({'sub': user, 'session_id': session, 'role': 'authenticated', 'email': email});
    final (code, out, err) = await psql("set request.jwt.claims = ${quoted(claims)};\nset role authenticated;\n$body");
    if (code == 0) return ok(out);

    final m = RegExp(r'ERROR:\s+(\w{5}): (.*)').firstMatch(err);
    return send(jsonEncode({'code': m?[1] ?? 'XX000', 'message': m?[2] ?? err}), 400);
  }
}

Future<SupabaseBackend> openShopApp(PgServer server, KeyValueStore store) async {
  final client = sb.SupabaseClient('https://shop.example.test', 'key', httpClient: MockClient(server.handle));
  addTearDown(client.dispose);
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 2)).millisecondsSinceEpoch ~/ 1000;
  await client.auth.setInitialSession(jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': server.user, 'exp': exp, 'session_id': server.session, 'role': 'authenticated'})}.x',
    'token_type': 'bearer', 'expires_in': 7200, 'refresh_token': 'r',
    'user': {'id': server.user, 'aud': 'authenticated', 'app_metadata': {}, 'user_metadata': {}, 'email': server.email, 'created_at': '2026-01-01T00:00:00Z'},
  }));
  final b = await SupabaseBackend.open(client: client, store: store, backupVault: MemoryVault(), hubShopId: 'my_shop', appBuild: 999);
  addTearDown(b.engine.dispose);
  return b;
}

/// A new shop's server, as tool/server_setup.py makes it.
Future<void> makeServer() async {
    await sql('drop database if exists $drillDb;\ncreate database $drillDb;', db: 'postgres');
    addTearDown(() => sql('drop database if exists $drillDb with (force);', db: 'postgres'));
    final made = await Process.run('python3', ['-c', r'''
import re, sys; sys.path.insert(0, "tool")
import server_setup as s
sql = s.build({"shop_id": "my_shop", "name_ar": "محل", "customer_no": 5, "country": "SA"}, "owner@shop.co", s.migrations())
print(open("supabase/tests/stub_supabase.sql").read(), open("supabase/tests/stub_extensions.sql").read(), re.sub(r"(?m)^create extension if not exists (http|pg_cron|pg_net)\b.*$", "", sql), sep="\n")
'''], environment: {'PYTHONIOENCODING': 'utf-8'}, stdoutEncoding: utf8);
    expect(made.exitCode, 0, reason: '${made.stderr}');
    await sql('${made.stdout}');
  await sql('''insert into auth.users (id, email, email_confirmed_at) values ('$drillOwner', 'owner@shop.co', now()), ('$drillSeller', 'seller@shop.co', now());
insert into auth.sessions (id, user_id) values ('$drillSession', '$drillOwner'), ('$sellerSession', '$drillSeller');
insert into public.members (shop_id, email, role, user_id) select id, 'seller@shop.co', 'sales', '$drillSeller' from public.shops;
-- The hub opens the shop's tools: the server hides the records of a closed one.
update public.features set released = true;
insert into public.shop_features (shop_id, feature, state) select s.id, f.key, 'on' from public.shops s, public.features f;''');
}
