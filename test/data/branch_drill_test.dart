/// Branches with the server's own rules: the owner's phone and an employee's,
/// each through its own sync, against a real local Postgres (see pg_server.dart).
@Timeout(Duration(minutes: 3))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/supabase/supabase_backend.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';

import 'pg_server.dart';

void main() {
  setUp(() => HomeShop.saudi = Terms.saudi = true);
  tearDown(() => HomeShop.saudi = Terms.saudi = false);

  test('one shop, two branches, two phones', skip: noPostgres, () async {
    await makeServer();
    await sql("update public.members set role = 'manager' where email = 'seller@shop.co';");
    Future<SupabaseBackend> phone(PgServer s) async {
      final b = await openShopApp(s, MemoryStore());
      await b.auth.restore();
      await b.engine.syncNow(); // may have begun before the sign-in was known
      await b.engine.syncNow();
      expect(b.auth.current.status, AuthStatus.signedIn);
      return b;
    }

    Future<void> sync(SupabaseBackend b) async {
      await b.engine.syncNow();
      expect([for (final o in b.queue.rejected) o.toJson()], isEmpty);
      expect(b.queue.pending, 0);
    }

    final owner = await phone(PgServer());
    final o = owner.local, s = o.branches!;
    expect(s.open, isTrue);
    expect(s.active, isFalse);
    // Before there were branches: all of this is the main one's.
    final first = await o.customers.add(Customer(id: newId(), name: 'قديم', createdAt: DateTime.now()));
    final piece = await o.pieces.save(ShopPiece(id: newId(), number: 0, name: 'خاتم', category: PieceCategory.values.first, karat: 21, weight: 5, createdAt: DateTime.now()));
    await sync(owner);

    s.add('الملز');
    final main = s.main, second = s.names.keys.last;
    s.show(second);
    final here = await o.customers.add(Customer(id: newId(), name: 'زبون الملز', createdAt: DateTime.now()));
    await o.stock.setOpening(21, 100);
    final m = o.membersT.values.firstWhere((m) => m.role == Role.manager);
    s.place(m.id, second);
    s.allow(m.id, receive: true);
    await sync(owner);

    final staff = await phone(PgServer(user: drillSeller, email: 'seller@shop.co', session: sellerSession));
    final f = staff.local, t = f.branches!;
    expect(t.names.values, ['الفرع الرئيسي', 'الملز']);
    expect(t.view, second);
    expect(f.customersT.keys, [here.id], reason: 'the server gives him his branch only');
    expect(f.pieces.piecesT, isEmpty);
    expect(t.stockOf(second, 21), 100);
    expect(t.sendFrom, isEmpty);

    // What he writes is his branch's, on the owner's phone too.
    final mine = await f.customers.add(Customer(id: newId(), name: 'جديد', createdAt: DateTime.now()));
    await sync(staff);
    await sync(owner);
    expect(s.of(mine.id), second);
    s.show(main);
    expect([for (final c in await o.customers.watchCustomers().first) c.id], [first.id]);

    // The owner sends the ring; he confirms, and it is on his display.
    s.send(from: main, to: second, pieceIds: [piece.id]);
    await sync(owner);
    await sync(staff);
    expect(t.incoming, hasLength(1));
    expect(await f.pieces.watchAvailable().first, isEmpty);
    t.confirm(t.incoming.single.id);
    await sync(staff);
    expect((await f.pieces.watchAvailable().first).map((p) => p.id), [piece.id]);
    await sync(owner);
    expect(s.of(piece.id), second);
    expect(s.transfers.single.received, isTrue);

    // Each branch's own books: he and the owner close the same day, each for one.
    final day = isoDate(DateTime.now());
    await f.expenses.add(Expense.create(date: day, category: 'إيجار', amountUsd: 20, note: ''));
    await f.cashCloses.add(CashClose.create(date: day, expected: const {'cash_sar': 100}, counted: const {'cash_sar': 90}));
    final hisShop = await f.workshops.saveWorkshop(Workshop(id: newId(), name: 'ورشة الملز'));
    await f.workshops.addMove(WorkshopMove(id: newId(), workshopId: hisShop.id, date: day, kind: MoveKind.goldOut, karat: 21, weight: 3));
    await f.orders.save(ShopOrder(id: newId(), kind: OrderKind.repair, date: day, title: 'سوار'));
    await sync(staff);
    s.show(main);
    await o.expenses.add(Expense.create(date: day, category: 'إيجار', amountUsd: 70, note: ''));
    await o.cashCloses.add(CashClose.create(date: day, expected: const {'cash_sar': 500}, counted: const {'cash_sar': 500}));
    await sync(owner);
    await sync(staff);
    expect([for (final e in f.expensesT.values) e.amountUsd], [20], reason: 'nothing of the other branch reaches his phone');
    expect(f.closesT, hasLength(1));
    Future<List<Object>> books() async => [
      for (final e in await o.expenses.watchExpenses().first) e.amountUsd,
      for (final c in await o.cashCloses.watchCloses().first) c.counted['cash_sar']!,
      (await o.workshops.watchWorkshops().first).length,
      (await o.workshops.watchMoves().first).length,
      (await o.orders.watchOrders(OrderKind.repair).first).length,
    ];
    expect(await books(), [70, 500, 0, 0, 0]);
    s.show(second);
    expect(await books(), [20, 90, 1, 1, 1]);
    s.show(null);
    expect((await books()).toSet(), {70, 20, 500, 90, 1}, reason: 'together: neither close replaced the other');

    // Moved to the other branch, his phone lets go of the first one's records.
    s.place(m.id, main);
    await sync(owner);
    await sync(staff);
    expect(f.customersT.keys, [first.id]);
    expect([for (final e in f.expensesT.values) e.amountUsd], [70]);
    expect(f.workshopsT, isEmpty);

    // The hub closes the tool: one shop again, for both.
    await sql("update public.shop_features set state = 'off' where feature = 'branches';");
    await sync(owner);
    await sync(staff);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await sync(owner);
    await sync(staff);
    expect(s.active, isFalse);
    expect(s.view, isNull);
    expect(f.customersT, hasLength(3));
  });
}
