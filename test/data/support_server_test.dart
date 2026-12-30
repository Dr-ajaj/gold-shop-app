import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// «الدعم الفني» of the real backend against a scripted server: with the new
/// functions, and before the owner of the server has added them.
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
    'user': {'id': uid, 'aud': 'authenticated', 'email': 'o@x.com', 'app_metadata': {}, 'user_metadata': {}, 'created_at': '2026-12-01T00:00:00Z'},
  });

  Future<(DataBackend, Map<String, Map<String, Object?>>)> start({required bool full}) async {
    final calls = <String, Map<String, Object?>>{};
    final client = sb.SupabaseClient(
      'http://localhost',
      'k',
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((q) async {
        final fn = q.url.pathSegments.last;
        if (fn.startsWith('support_')) calls[fn] = (jsonDecode(q.body) as Map).cast();
        http.Response answer(Object? body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json; charset=utf-8'}, request: q);
        final isNew = const {'support_chat_state', 'support_chat_request', 'support_write', 'support_media'}.contains(fn);
        if (isNew && !full) return answer({'code': 'PGRST202', 'message': 'Could not find the function'}, 404);
        return answer(switch (fn) {
          'token' => jsonDecode(session),
          'access_status' => {
              'member': {'id': 'm', 'shop_id': 'shop', 'user_id': uid, 'email': 'o@x.com', 'role': 'owner', 'active': true, 'blocked_by_developer': false},
            },
          'support_chat_state' => {'on': true, 'status': 'active', 'id': 's'},
          'support_chat_request' => {'on': true, 'status': 'pending', 'id': 's', 'subject': 'x', 'wait_minutes': 30},
          'support_media' => base64Encode([1, 2, 3]),
          'support_thread' => [
              {'id': 'a', 'body': 'مرحبا', 'from_developer': true, 'created_at': '2026-12-30T10:00:00Z'},
              if (full) {'id': 'b', 'body': 'رسالة صوتية', 'from_developer': false, 'created_at': '2026-12-30T10:01:00Z', 'media_kind': 'voice', 'media_seconds': 7, 'media_wave': '0f', 'reply_to': 'a'},
            ],
          _ => <String, Object?>{},
        });
      }),
    );
    await client.auth.recoverSession(session);
    final b = await SupabaseBackend.open(client: client, store: MemoryStore(), appBuild: 45);
    await b.auth.recheck();
    addTearDown(client.dispose);
    return (b.data, calls);
  }

  test('a server without the sessions: the open thread, text only, as before', () async {
    final (b, calls) = await start(full: false);
    expect((await b.supportSessions!.state()).on, isFalse);
    expect((await b.supportChat!.thread()).single.body, 'مرحبا');
    expect((b.supportChat!.recorder, b.supportChat!.replies), (null, false));
    await b.supportChat!.send(' كيفك ');
    expect(calls['support_send'], {'p_shop': 'shop', 'p_body': 'كيفك'});
    expect(calls, isNot(contains('support_write')));
  });

  test('a server with them: session, recording, answer', () async {
    final (b, calls) = await start(full: true);
    expect((await b.supportSessions!.request(' x ')).status, SupportSessionStatus.pending);
    expect(calls['support_chat_request'], {'p_shop': 'shop', 'p_subject': 'x'});
    expect((await b.supportSessions!.state()).status, SupportSessionStatus.active);
    final voice = (await b.supportChat!.thread()).last;
    expect((voice.body, voice.media?.length.inSeconds, voice.replyTo), ('', 7, 'a'));
    expect(voice.media?.bytes, [1, 2, 3]);
    expect((b.supportChat!.recorder != null, b.supportChat!.replies), (true, true));
    await b.supportChat!.send('', media: voice.media, replyTo: 'a');
    expect(calls['support_write'], {'p_shop': 'shop', 'p_body': '', 'p_kind': 'voice', 'p_data': 'AQID', 'p_seconds': 7, 'p_wave': '0f', 'p_reply': 'a'});
    expect(calls, isNot(contains('support_send')));
  });
}
