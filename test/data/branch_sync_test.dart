import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/data/data.dart';

/// What a real shop's branches write to the server, and what they read back.
void main() {
  late FakeBackend f;
  late BranchStore s;
  late List<(String, String, Map<String, Object?>)> sent;

  setUp(() {
    f = FakeBackend(signedInAs: Role.owner, openTools: true);
    s = f.branches = BranchStore(f);
    s.rebuild();
    sent = [];
    f.writeHook = (t, k, r) => sent.add((t, k, r));
  });

  List<String> kinds() => [for (final (t, k, _) in sent) '$t/$k'];

  test('without a second branch nothing speaks of branches or writes about them', () async {
    expect(s.active, isFalse);
    expect(s.view, isNull);
    expect(s.canTransfer, isFalse);
    final c = await f.customers.watchCustomers().first;
    await f.customers.update(c.first.copyWith(name: 'اسم'));
    expect(kinds(), everyElement(isNot(startsWith('branch'))));
  });

  test('the first added branch also names the main one', () {
    s.add('الملز');
    expect(kinds(), ['branches/upsert', 'branches/upsert']);
    expect(sent.first.$3['main'], isTrue);
    expect(sent.last.$3['main'], isFalse);
    expect(s.names.values, ['الفرع الرئيسي', 'الملز']);
  });

  test('a new record says its branch before itself; an old one never moves', () async {
    s.add('الملز');
    final second = s.names.keys.last;
    s.show(second);
    sent.clear();
    await f.customers.add(Customer(id: newId(), name: 'جديد', createdAt: DateTime(2026, 12, 27)));
    expect(kinds().take(2), ['branch_of/upsert', 'customers/upsert']);
    expect(sent.first.$3['branch_id'], second);
    s.show(null);
    final old = (await f.customers.watchCustomers().first).firstWhere((c) => c.name != 'جديد');
    s.show(second);
    sent.clear();
    await f.customers.update(old.copyWith(name: 'معدل'));
    expect(kinds(), ['customers/upsert']);
    expect(s.of(old.id), s.main);
  });

  test('stock, transfers and staff', () {
    s.add('الملز');
    final to = s.names.keys.last;
    sent.clear();
    s.show(to);
    f.stock.setOpening(21, 40);
    expect(kinds(), ['opening_edits/insert', 'branch_stock/branch_stock'], reason: 'the main opening stays as it was');
    sent.clear();
    s.send(from: to, to: s.main, karat: 21, grams: 5);
    s.confirm(s.transfers.single.id);
    expect(kinds(), ['transfers/insert', 'transfers/receive']);
    final m = f.membersT.values.firstWhere((m) => m.role != Role.owner);
    sent.clear();
    s.place(m.id, to);
    s.allow(m.id, send: true);
    expect(sent.last.$3, {'id': m.id, 'branch_id': to, 'can_send': true, 'can_receive': false});
  });

  test('the rows read back give the same picture', () {
    s.add('الملز');
    final to = s.names.keys.last;
    s.show(to);
    f.stock.setOpening(21, 40);
    s.weigh(to, 21, 39);
    s.send(from: to, to: s.main, karat: 21, grams: 5);
    s.confirm(s.transfers.single.id);
    final m = f.membersT.values.firstWhere((m) => m.role != Role.owner);
    s.place(m.id, null);
    final before = (s.stockOf(to, 21), s.stockOf(s.main, 21), {...s.weighed}, {...s.names}, s.openingEdits.length);
    s.rebuild();
    expect((s.stockOf(to, 21), s.stockOf(s.main, 21)), (before.$1, before.$2));
    expect(s.weighed, before.$3);
    expect(s.names, before.$4);
    expect(s.openingEdits, hasLength(before.$5));
    expect(s.allBranchMembers, {m.id});
    expect(s.transfers.single.received, isTrue);
  });

  test('closing the tool hides the branches and keeps them', () {
    s.add('الملز');
    f.features = FeatureStore(MemoryStore());
    expect(s.active, isFalse);
    expect(s.view, isNull);
    expect(s.names, hasLength(2));
  });
}
