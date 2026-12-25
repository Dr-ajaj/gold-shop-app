import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

void main() {
  FakeBackend open({Role role = Role.owner}) => FakeBackend(signedInAs: role, showcase: true, openTools: true);

  test('a count keeps the difference and leaves the stock alone', () {
    final s = open().branches!;
    final before = s.stockOf(BranchStore.olaya, 21);
    final c = s.saveCount(BranchStore.olaya, {21: before - 0.35});
    expect(c.matches, isFalse);
    expect(c.lines.single.book, before);
    expect(s.stockOf(BranchStore.olaya, 21), before);
  });

  test('only who may edit the stock saves a count', () {
    expect(() => open(role: Role.sales).branches!.saveCount(BranchStore.olaya, {21: 1}), throwsA(isA<DataException>()));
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

  test('a real shop has no count or log', () {
    expect(FakeBackend(signedInAs: Role.owner).branches, isNull);
  });
}
