import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/sync/sealed_store.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

/// Stands for the system key store of one device.
class _Guard implements KeyGuard {
  _Guard(this.x, {this.works = true});
  final int x;
  bool works;
  @override
  Future<List<int>> wrap(List<int> k) async => works ? [x, for (final b in k) b ^ x] : throw StateError('no key store');
  @override
  Future<List<int>> unwrap(List<int> w) async => works && w.first == x ? [for (final b in w.skip(1)) b ^ x] : throw StateError('other device');
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('seal'));
  tearDown(() => dir.deleteSync(recursive: true));
  String raw(String k) => File('${dir.path}/$k.json').readAsStringSync();

  test('old readable files are encrypted, and read back after a restart', () async {
    await FileStore(dir).write('cache', '{"name":"زبون"}');
    var s = await SealedStore.open(dir, _Guard(7));
    expect(raw('cache'), isNot(contains('زبون')));
    expect(await s.read('cache'), '{"name":"زبون"}');
    final big = 'سطر' * 20000;
    await s.write('sync_queue', big);
    s = await SealedStore.open(dir, _Guard(7));
    expect(await s.read('sync_queue'), big);
    expect(await s.read('none'), isNull);
  });

  test('the last of many quick writes stays', () async {
    final s = await SealedStore.open(dir, _Guard(7));
    await Future.wait([for (var i = 0; i < 20; i++) s.write('q', i.isEven ? 'x' * 30000 + '$i' : '$i')]);
    expect(await s.read('q'), '19');
  });

  test('files copied to another device stay unreadable, and are put aside, not deleted', () async {
    await (await SealedStore.open(dir, _Guard(7))).write('cache', 'سر');
    final s = await SealedStore.open(dir, _Guard(9));
    expect(await s.read('cache'), isNull);
    await s.write('cache', 'جديد');
    expect(await s.read('cache'), 'جديد');
    expect(dir.listSync().where((f) => f.path.endsWith('.old')), hasLength(2));
  });

  test('no working key store: the app goes on with plain files', () async {
    await FileStore(dir).write('cache', 'a');
    final s = await SealedStore.open(dir, _Guard(7, works: false));
    expect(await s.read('cache'), 'a');
    await s.write('cache', 'b');
    expect(raw('cache'), 'b');
  });
}
