import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The hub shows what `server_version()` answers, so the newest migration must
/// carry its own number.
void main() {
  test('newest migration sets server_version() to its number', () {
    int n(File f) => int.parse(RegExp(r'_v(\d+)_').firstMatch(f.path)?.group(1) ?? '0');
    final files = Directory('supabase/migrations').listSync().whereType<File>().where((f) => n(f) >= 168).toList()..sort((a, b) => n(a) - n(b));
    final body = RegExp(r'function public\.server_version\(\)[\s\S]*?select (\d+)').firstMatch(files.last.readAsStringSync())?.group(1);
    expect(body, '${n(files.last)}');
  });
}
