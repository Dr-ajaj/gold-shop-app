import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// The real backend against a scripted server: a device the server shut stays
/// shut without internet, and a lost registration is repeated.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const uid = '00000000-0000-0000-0000-0000000000c1';

  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
  final session = jsonEncode({
    'access_token': '${b64({'alg': 'HS256'})}.${b64({'sub': uid, 'exp': exp, 'session_id': 's1'})}.x',
    'refresh_token': 'r',
    'token_type': 'bearer',
    'expires_in': 86400,
    'expires_at': exp,
    'user': {'id': uid, 'aud': 'authenticated', 'email': 's@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z'},
  });

  Future<(SupabaseBackend, List<String>)> start(KeyValueStore store, List<String> states) async {
    final calls = <String>[];
    var i = 0;
    final client = sb.SupabaseClient(
      'http://localhost',
      'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        final fn = q.url.pathSegments.last;
        calls.add(fn);
        if (states.isEmpty) throw http.ClientException('offline');
        final state = states[i.clamp(0, states.length - 1)];
        Object? body = fn == 'token' ? jsonDecode(session) : <String, Object?>{};
        if (fn == 'access_status') {
          i++;
          body = {
            'device_state': state,
            'member': {'id': 'm', 'shop_id': 'shop', 'user_id': uid, 'email': 's@x.com', 'role': 'sales', 'active': true, 'blocked_by_developer': state != 'ok', 'blocked_reason': state == 'ok' ? null : 'r'},
          };
        }
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'}, request: q);
      }),
    );
    await client.auth.recoverSession(session);
    final b = await SupabaseBackend.open(client: client, store: store, appBuild: 42);
    await b.auth.recheck();
    addTearDown(client.dispose);
    return (b, calls);
  }

  test('a waiting device stays shut offline, and opens once approved', () async {
    final store = MemoryStore();
    final (a, _) = await start(store, ['ok']);
    expect(a.local.auth.current.status, AuthStatus.signedIn);
    final (b, _) = await start(store, ['pending']);
    expect((b.local.auth.current.status, b.local.auth.current.deviceState), (AuthStatus.blocked, 'pending'));
    final (c, _) = await start(store, []);
    expect((c.local.auth.current.status, c.local.auth.current.deviceState), (AuthStatus.blocked, 'pending'), reason: 'offline');
    final (d, _) = await start(store, ['ok']);
    expect(d.local.auth.current.status, AuthStatus.signedIn);
  });

  test('a developer block keeps its reason', () async {
    final (b, _) = await start(MemoryStore(), ['blocked']);
    expect((b.local.auth.current.deviceState, b.local.auth.current.reason), ('blocked', 'r'));
  });

  test('a lost registration is sent again', () async {
    final (b, calls) = await start(MemoryStore(), ['unregistered', 'ok']);
    expect(b.local.auth.current.status, AuthStatus.signedIn);
    expect(calls.where((c) => c == 'register_device').length, greaterThanOrEqualTo(2));
  });

  test('signing in on a waiting or blocked device keeps the session for its screen', () async {
    for (final state in ['pending', 'blocked']) {
      final (b, _) = await start(MemoryStore(), [state]);
      await expectLater(b.auth.signInWithEmail('s@x.com', 'x'), throwsA(isA<AuthException>().having((e) => e.kind, 'kind', AuthErrorKind.pendingApproval)));
      expect((b.local.auth.current.status, b.local.auth.current.deviceState), (AuthStatus.blocked, state));
    }
  });

  test('only the developer’s own words are shown as the reason', () {
    expect(deviceBlockReason('هالجهاز محظور'), '');
    expect(deviceBlockReason('هالجهاز محظور من المطوّر (سرقة)'), 'سرقة');
    expect(deviceBlockReason('r'), 'r');
  });

  test('two registrations at once send one device id', () async {
    final ids = <String>{};
    final client = sb.SupabaseClient(
      'http://localhost',
      'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        if (q.url.pathSegments.last == 'register_device') ids.add((jsonDecode(q.body) as Map)['p_device'] as String);
        return http.Response('{}', 200, headers: {'content-type': 'application/json'}, request: q);
      }),
    );
    addTearDown(client.dispose);
    final b = await SupabaseBackend.open(client: client, store: _SlowStore(), appBuild: 42);
    await Future.wait([b.registerDevice(), b.registerDevice()]);
    expect(ids, hasLength(1));
  });
}

/// Answers later, like the phone's secure storage.
class _SlowStore extends MemoryStore {
  @override
  Future<String?> read(String key) async {
    final v = await super.read(key);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return v;
  }
}
