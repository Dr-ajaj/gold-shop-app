// ignore_for_file: avoid_print
// Manual integration check (NOT part of CI):
//   dart run tool/check_live_auth.dart
// Signs up a throwaway user against the live project and verifies that,
// without a `members` row, shop data is not readable. Prints the email so the
// user can be deleted afterwards (delete from auth.users where email = ...).
import 'dart:convert';
import 'dart:io';

const url = 'https://llzpjbbgmauobyykajtg.supabase.co';
const key = 'sb_publishable_sQ3bHS7aeIIlDioLahwEWQ_iJ3c8Qw_';

Future<(int, dynamic)> call(String method, String path, {Map<String, Object?>? body, String? token}) async {
  final c = HttpClient();
  final r = await c.openUrl(method, Uri.parse('$url$path'));
  r.headers
    ..set('apikey', key)
    ..set('Authorization', 'Bearer ${token ?? key}')
    ..set('Content-Type', 'application/json');
  if (body != null) r.write(jsonEncode(body));
  final res = await r.close();
  final text = await res.transform(utf8.decoder).join();
  c.close();
  return (res.statusCode, text.isEmpty ? null : jsonDecode(text));
}

Future<void> main() async {
  final email = 'zz.logincheck.${DateTime.now().millisecondsSinceEpoch}@mailinator.com';
  print('test email: $email');
  final (s1, b1) = await call('POST', '/auth/v1/signup', body: {'email': email, 'password': 'Tmp-check-9f3k2!'});
  print('signup body: $b1');
  print('signup: $s1 session=${b1 is Map && b1['access_token'] != null}');
  var token = b1 is Map ? b1['access_token'] as String? : null;
  if (token == null) {
    final (s2, b2) = await call('POST', '/auth/v1/token?grant_type=password', body: {'email': email, 'password': 'Tmp-check-9f3k2!'});
    print('sign-in before confirm: $s2 ${b2 is Map ? b2['error_code'] : ''}');
    token = b2 is Map ? b2['access_token'] as String? : null;
  }
  if (token == null) {
    print('RESULT: no session (email confirmation required) - cannot read shop data either. OK');
    return;
  }
  for (final t in ['members', 'sales', 'customers', 'purchases', 'expenses', 'settings']) {
    final (s, b) = await call('GET', '/rest/v1/$t?select=*&limit=5', token: token);
    final rows = b is List ? b.length : -1;
    print('$t: HTTP $s rows=$rows ${rows == 0 ? "OK (blocked by RLS)" : "CHECK!"}');
  }
}
