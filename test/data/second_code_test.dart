import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// The developer's second sign-in code (v161) against a scripted server with
/// two phones: the password alone stops at the code, either phone opens it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const uid = '00000000-0000-0000-0000-0000000000d1';
  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
  final codes = [
    for (final id in ['f1', 'f2']) {'id': id, 'factor_type': 'totp', 'status': 'verified', 'created_at': '2026-12-01T00:00:00Z', 'updated_at': '2026-12-01T00:00:00Z'},
  ];

  Map<String, Object?> user({required bool codesOn}) => {
    'id': uid, 'aud': 'authenticated', 'email': 'd@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z',
    if (codesOn) 'factors': codes,
  };
  Map<String, Object?> session(String aal, {required bool codesOn}) => {
    'access_token': '${b64({'alg': 'HS256'})}.${b64({'sub': uid, 'exp': exp, 'session_id': 's1', 'aal': aal})}.x',
    'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 86400, 'expires_at': exp,
    'user': user(codesOn: codesOn),
  };

  /// [known]: the saved session already knows about the codes.
  Future<SupabaseBackend> start({required bool codesOn, bool known = true, String aal = 'aal1'}) async {
    final client = sb.SupabaseClient(
      'http://localhost', 'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        final path = q.url.path;
        final up = (q.headers['Authorization'] ?? '').contains(b64({'sub': uid, 'exp': exp, 'session_id': 's1', 'aal': 'aal2'}));
        Object? body = <String, Object?>{};
        var status = 200;
        if (path.endsWith('/user')) body = user(codesOn: codesOn);
        if (path.endsWith('access_status')) body = {'device_state': 'ok', 'developer': up || !codesOn, 'member': null};
        if (path.endsWith('/challenge')) body = {'id': 'c', 'type': 'totp', 'expires_at': exp};
        if (path.endsWith('/verify')) {
          final right = path.contains('/f2/') && (jsonDecode(q.body) as Map)['code'] == '222222';
          status = right ? 200 : 422;
          body = right ? session('aal2', codesOn: true) : {'code': 'mfa_verification_failed', 'error_code': 'mfa_verification_failed', 'msg': 'Invalid TOTP code entered'};
        }
        return http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'}, request: q);
      }),
    );
    await client.auth.recoverSession(jsonEncode(session(aal, codesOn: codesOn && known)));
    final b = await SupabaseBackend.open(client: client, store: MemoryStore(), appBuild: 42);
    await b.auth.recheck();
    addTearDown(client.dispose);
    return b;
  }

  AuthStatus at(SupabaseBackend b) => b.local.auth.current.status;

  test('no code turned on: the developer signs in as before', () async {
    expect(at(await start(codesOn: false)), AuthStatus.developer);
  });

  test('password only stops at the code; a wrong code stays, the second phone opens', () async {
    final b = await start(codesOn: true);
    expect(at(b), AuthStatus.needsCode);
    expect(authRedirect(b.local.auth.current, '/main'), '/login');
    await expectLater(b.auth.verifyCode('111111'), throwsA(isA<AuthException>().having((e) => e.kind, 'kind', AuthErrorKind.wrongCode)));
    expect(at(b), AuthStatus.needsCode);
    await b.auth.verifyCode('222222');
    expect(at(b), AuthStatus.developer);
  });

  test('a session from before the code was turned on also stops', () async {
    expect(at(await start(codesOn: true, known: false)), AuthStatus.needsCode);
  });

  test('a session that passed the code is not asked again', () async {
    expect(at(await start(codesOn: true, aal: 'aal2')), AuthStatus.developer);
  });
}
