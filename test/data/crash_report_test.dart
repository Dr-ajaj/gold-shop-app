import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/crash_report/crash_report.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

void main() {
  var now = DateTime.utc(2026, 12, 13, 10);
  CrashReporter make(KeyValueStore store, CrashSink sink) => CrashReporter(
    store: store,
    sink: sink,
    shopId: 'dar_dahab',
    appVersion: '1.3.16',
    appBuild: 30,
    platform: 'android',
    now: () => now,
  );
  final st = StackTrace.fromString('#0 SaleForm.save (package:gold_shop_app/features/sales/sale_form.dart:120:7)\n#1 _Tap.call (package:flutter/x.dart:9:1)');
  final st2 = StackTrace.fromString('#0 Reports.build (package:gold_shop_app/features/reports/r.dart:40:3)');

  setUp(() => now = DateTime.utc(2026, 12, 13, 10));

  test('message loses numbers and emails (§15)', () {
    final m = cleanCrashMessage('بيعة 4500000 ل.س وزن 12.5 غ للزبون ali@x.com تلفون 0991234567');
    expect(m.contains(RegExp(r'\d')), isFalse);
    expect(m.contains('ali@x.com'), isFalse);
    expect(m, contains('<email>'));
    expect(cleanCrashMessage('x' * 1000).length, crashMessageMax + 1);
  });

  test('same error repeated = one kind with a counter', () async {
    final sink = FakeCrashSink();
    final r = make(MemoryStore(), sink);
    await r.record(StateError('bad 1'), st);
    now = now.add(const Duration(minutes: 5));
    await r.record(StateError('bad 2'), st);
    await r.record(ArgumentError('other'), st2);
    expect(r.pending.length, 2);
    final first = r.pending.values.first;
    expect(first.count, 2);
    expect(first.lastAt, now);
    expect(first.platform, 'android');
    expect(first.appVersion, '1.3.16');
  });

  test('offline keeps reports, survives restart, sends later', () async {
    final store = MemoryStore();
    final sink = FakeCrashSink()..online = false;
    final r = make(store, sink);
    await r.record(StateError('a'), st);
    expect(await r.flush(), 0);
    expect(r.pending.length, 1);

    final r2 = make(store, sink);
    await r2.load();
    expect(r2.pending.length, 1);
    sink.online = true;
    expect(await r2.flush(), 1);
    expect(sink.received.single.kind, 'StateError');
    expect(r2.pending, isEmpty);
    expect(await r2.flush(), 0);
  });

  test('at most 20 new kinds per hour; repeats still count', () async {
    final r = make(MemoryStore(), FakeCrashSink());
    for (var i = 0; i < 25; i++) {
      await r.record(StateError('e'), StackTrace.fromString('#0 f$i (package:a/b.dart:1:1)'));
    }
    expect(r.pending.length, crashNewPerHour);
    expect(await r.record(StateError('e'), StackTrace.fromString('#0 f0 (package:a/b.dart:1:1)')), isTrue);
    now = now.add(const Duration(hours: 1));
    expect(await r.record(StateError('e'), StackTrace.fromString('#0 late (package:a/b.dart:1:1)')), isTrue);
  });

  test('stack keeps only the first lines', () {
    final long = List.generate(30, (i) => '#$i f (package:a/b.dart:$i:1)').join('\n');
    expect(trimCrashStack(long).split('\n').length, crashStackLines);
  });

  test('a broken store never throws', () async {
    final r = make(_BrokenStore(), FakeCrashSink());
    expect(await r.record(StateError('x'), st), isTrue);
    expect(await r.flush(), 1);
  });
}

class _BrokenStore implements KeyValueStore {
  @override
  Future<String?> read(String key) => throw Exception('disk');
  @override
  Future<void> write(String key, String value) => throw Exception('disk');
}
