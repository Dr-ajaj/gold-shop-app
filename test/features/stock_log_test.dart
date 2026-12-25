import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/stock_period.dart';

void main() {
  FakeBackend open({Role role = Role.owner}) => FakeBackend(signedInAs: role, showcase: true, openTools: true);

  test('a weighing keeps the difference and leaves the stock alone', () {
    final s = open().branches!;
    final before = s.stockOf(BranchStore.olaya, 21);
    s.weigh(BranchStore.olaya, 21, before - 0.35);
    expect(s.weighed[(BranchStore.olaya, 21)], -0.35);
    expect(s.stockOf(BranchStore.olaya, 21), before);
    s.weigh(BranchStore.olaya, 21, null);
    expect(s.weighed, isEmpty);
  });

  test('only who may edit the stock records a weight', () {
    expect(() => open(role: Role.sales).branches!.weigh(BranchStore.olaya, 21, 1), throwsA(isA<DataException>()));
  });

  test('the period of an export opens, moves and closes like the stock', () {
    final f = open();
    final s = f.branches!;
    s.send(from: BranchStore.olaya, to: BranchStore.malaz, karat: 21, grams: 5);
    final all = stockPeriod(s, '2000-01-01', '2999-01-01', const []);
    for (final r in all.rows) {
      expect((r.closing * 100).round(), ((r.opening + r.added - r.removed) * 100).round());
      expect(r.closing, closeTo(s.stockOf(BranchStore.olaya, r.karat) + s.stockOf(BranchStore.malaz, r.karat), .001));
    }
    final before = stockPeriod(s, '1990-01-01', '1990-01-02', const []);
    expect(before.movements, isEmpty);
    expect(before.rows.every((r) => r.opening == r.closing), isTrue);
  });

  test('the movements of a branch add up to what its stock moved', () async {
    final f = open();
    final s = f.branches!;
    s.send(from: BranchStore.olaya, to: BranchStore.malaz, karat: 21, grams: 5);
    s.confirm(s.transfers.single.id);
    s.show(BranchStore.olaya);
    await DataBackend.fake(f).stock.setOpening(21, (s.opening[21] ?? 0) + 2);
    for (final (branch, opening) in [(BranchStore.olaya, f.openingT), (BranchStore.malaz, s.openingSecond)]) {
      for (final k in [18, 21, 24]) {
        final moved = s.movements(branch).where((m) => m.karat == k && m.kind != MovementKind.opening).fold<int>(0, (a, m) => a + (m.grams * 100).round());
        expect((opening[k]! * 100).round() + moved, (s.stockOf(branch, k) * 100).round(), reason: '$branch $k');
      }
    }
    expect(s.movements(BranchStore.olaya).any((m) => m.kind == MovementKind.opening && m.grams == 2), isTrue);
  });

  test('a real shop has no weighing or log', () {
    expect(FakeBackend(signedInAs: Role.owner).branches, isNull);
  });
}
