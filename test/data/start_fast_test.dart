import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// The Saudi app shows its first screen without waiting for the server
/// (2026-12-26: a white page for seconds), and carries the name the server gives.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const uid = '00000000-0000-0000-0000-0000000000d1', shop = '00000000-0000-0000-0000-0000000000aa';
  const answerTime = Duration(milliseconds: 100);
  String b64(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');

  Future<(SupabaseBackend, int, int)> start({required bool wait, Duration answerTime = answerTime}) async {
    HomeShop.saudi = true;
    addTearDown(() => HomeShop.saudi = false);
    final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    final user = {'id': uid, 'aud': 'authenticated', 'email': 'o@x.com', 'app_metadata': <String, Object?>{}, 'user_metadata': <String, Object?>{}, 'created_at': '2026-12-01T00:00:00Z'};
    final client = sb.SupabaseClient(
      'http://localhost', 'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        await Future<void>.delayed(answerTime);
        final body = switch (q.url.path.split('/').last) {
          'device_ping' => true,
          'user' => user,
          'access_status' => {
            'device_state': 'ok',
            'developer': false,
            'member': {'id': 'm', 'shop_id': shop, 'email': 'o@x.com', 'role': 'owner', 'user_id': uid},
            'license': {'type': 'permanent', 'active': true, 'name_ar': 'العميل رقم 1'},
          },
          'my_features' => {'open': ['expenses'], 'known': ['expenses']},
          _ => q.url.path.contains('/rpc/') ? <String, Object?>{} : <Object?>[],
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'}, request: q);
      }),
    );
    addTearDown(client.dispose);
    await client.auth.recoverSession(jsonEncode({
      'access_token': '${b64({'alg': 'HS256'})}.${b64({'sub': uid, 'exp': exp, 'session_id': 's1', 'aal': 'aal1'})}.x',
      'refresh_token': 'r', 'token_type': 'bearer', 'expires_in': 86400, 'expires_at': exp, 'user': user,
    }));
    final w = Stopwatch()..start();
    final b = await SupabaseBackend.open(client: client, store: MemoryStore(), appBuild: 46, waitForSignIn: wait);
    final screen = w.elapsedMilliseconds;
    while (b.auth.current.status == AuthStatus.unknown) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return (b, screen, w.elapsedMilliseconds);
  }

  test('the first screen comes before any answer; the shop follows by itself', () async {
    final (b, screen, ready) = await start(wait: false);
    // ignore: avoid_print
    print('first screen $screen ms, signed in $ready ms (server answers in ${answerTime.inMilliseconds} ms)');
    expect(screen, lessThan(answerTime.inMilliseconds));
    expect(b.auth.current.status, AuthStatus.signedIn);
    expect(b.local.features.isOpen('expenses'), isTrue);
    expect(b.license.current.info?.shopName, 'العميل رقم 1');
  });

  test('the whole shop is on screen after a few trips to the server, not twenty', () async {
    const trip = Duration(milliseconds: 200); // measured from his phone
    final w = Stopwatch()..start();
    final (b, _, ready) = await start(wait: false, answerTime: trip);
    await b.engine.syncNow();
    // ignore: avoid_print
    print('signed in $ready ms, all the data ${w.elapsedMilliseconds} ms');
    expect(w.elapsedMilliseconds, lessThan(trip.inMilliseconds * 7));
  });
}
