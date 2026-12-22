import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/supabase/paging.dart';

void main() {
  Future<List<Map<String, Object?>>> Function(String?, int) server(int n, List<String?> calls) {
    final ids = [for (var i = 0; i < n; i++) i.toString().padLeft(6, '0')];
    return (after, limit) async {
      calls.add(after);
      return [for (final id in ids.where((x) => after == null || x.compareTo(after) > 0).take(limit)) {'id': id}];
    };
  }

  for (final n in [0, 1, 499, 500, 501, 1000, 1201, 2500]) {
    test('reads all $n rows once', () async {
      final calls = <String?>[];
      final rows = await fetchAllRows(server(n, calls));
      expect(rows.map((r) => r['id']).toSet().length, n);
      expect(rows.length, n);
      expect(calls.length, n ~/ 500 + 1);
    });
  }

  test('a failing page fails the whole read (the cache is not replaced)', () {
    var i = 0;
    expect(
      fetchAllRows((after, limit) async {
        if (i++ > 0) throw StateError('offline');
        return [for (var k = 0; k < limit; k++) {'id': '$k'}];
      }),
      throwsStateError,
    );
  });
}
