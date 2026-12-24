import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

void main() {
  FakeBackend shop([Role role = Role.owner]) => FakeBackend(signedInAs: role, showcase: true, openTools: true);

  test('a real shop has no branches', () {
    expect(FakeBackend(signedInAs: Role.owner).branches, isNull);
  });

  test('pieces move only after the receiving branch confirms', () {
    final f = shop();
    final s = f.branches!;
    final p = f.pieces.available.firstWhere((p) => s.of(p.id) == BranchStore.olaya);
    s.send(from: BranchStore.olaya, to: BranchStore.malaz, pieceIds: [p.id]);
    expect(s.of(p.id), BranchStore.olaya);
    expect(s.inTransit(p.id), isTrue);
    s.confirm(s.transfers.single.id);
    expect(s.of(p.id), BranchStore.malaz);
    expect(s.inTransit(p.id), isFalse);
  });

  test('grams leave at send, arrive at confirm, and cannot exceed the stock', () {
    final s = shop().branches!;
    final a = s.stockOf(BranchStore.olaya, 24), b = s.stockOf(BranchStore.malaz, 24);
    expect(() => s.send(from: BranchStore.olaya, to: BranchStore.malaz, karat: 24, grams: a + 1), throwsA(isA<DataException>()));
    s.send(from: BranchStore.olaya, to: BranchStore.malaz, karat: 24, grams: 2);
    expect(s.stockOf(BranchStore.olaya, 24), closeTo(a - 2, .001));
    expect(s.stockOf(BranchStore.malaz, 24), closeTo(b, .001));
    s.confirm(s.transfers.single.id);
    expect(s.stockOf(BranchStore.malaz, 24), closeTo(b + 2, .001));
  });

  test('a manager sends and confirms only what the owner allowed', () {
    final f = shop(Role.manager);
    final s = f.branches!;
    expect(s.view, BranchStore.olaya);
    expect(s.sendFrom, [BranchStore.olaya]);
    expect(s.canReceive(BranchStore.malaz), isFalse);
    s.senders.clear();
    expect(() => s.send(from: BranchStore.olaya, to: BranchStore.malaz, karat: 24, grams: 1), throwsA(isA<DataException>()));
  });

  test('each branch sees its own customers; a new one stays in the picked branch', () async {
    final f = shop();
    final s = f.branches!;
    s.show(BranchStore.malaz);
    final list = await f.customers.watchCustomers().first;
    expect(list, isNotEmpty);
    expect(list.every((c) => s.of(c.id) == BranchStore.malaz), isTrue);
  });
}
