import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Required (إجباري) vs optional (عادي) releases outside the app: the release
/// workflow, the manifest scripts (their Python tests) and the pg_cron sync.
void main() {
  test('release scripts: python tests (policy file, override, min_build of latest.json)', () async {
    final r = await Process.run('python3', ['-I', '-m', 'unittest', 'discover', '-s', 'distribution/scripts', '-p', 'test_*.py']);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('release workflow: manual `required` input overrides release.json and reaches update_manifests', () {
    final y = File('.github/workflows/release.yml').readAsStringSync();
    final input = RegExp(r"\n      required:\n(?:        .*\n)+").firstMatch(y)?.group(0) ?? '';
    expect(input, contains('type: choice'));
    expect(input, contains("options: ['auto', 'true', 'false']"));
    expect(input, contains("default: 'auto'"));
    expect(y, contains(r'''release_policy.py --shop "$SHOP" --override "${{ github.event.inputs.required || 'auto' }}"'''));
    expect(y, contains(r'required: ${{ steps.meta.outputs.required }}'));
    expect(y, contains(r'REQUIRED: ${{ needs.prepare.outputs.required }}'));
    expect(y, contains(r'--required "${REQUIRED:-true}"'));
  });

  test('dar_dahab: the coming release is optional (owners are not forced)', () {
    expect(File('shops/dar_dahab/release.json').readAsStringSync().replaceAll(RegExp(r'\s'), ''), '{"required":false}');
  });

  test('pg_cron sync reads min_build, falling back to build', () {
    final dir = Directory('supabase/migrations');
    final files = dir.listSync().whereType<File>().where((f) => f.readAsStringSync().contains('function private.sync_min_build_from_manifest()')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final latest = files.last.readAsStringSync();
    expect(files.last.path, endsWith('_v130_required_min_build.sql'));
    expect(latest, contains("v_doc ->> 'min_build'"));
    expect(latest.indexOf("'min_build'"), lessThan(latest.indexOf("v_doc ->> 'build'")));
    expect(latest, contains('v_build <= private.min_build()')); // never lowers
  });
}
