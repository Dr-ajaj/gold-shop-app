import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_logic.dart' show waPhone;
import 'package:gold_shop_app/features/diamond/diamond_logic.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';

void main() {
  group('wealth', () {
    test('grams at today\'s price, empty and negative karats left out', () {
      const stock = [
        StockLine(karat: 24, opening: 10, purchased: 0, sold: 0),
        StockLine(karat: 21, opening: 0, purchased: 100, sold: 20),
        StockLine(karat: 18, opening: 0, purchased: 0, sold: 5),
        StockLine(karat: 14, opening: 0, purchased: 0, sold: 0),
      ];
      final w = Wealth.of(stock, (k) => k * 5.0);
      expect(w.lines.map((l) => l.karat), [24, 21]);
      expect(w.usd, closeTo(10 * 120 + 80 * 105, 1e-9));
      expect(w.pure, closeTo(10 + 80 * 21 / 24, 1e-9));
      expect(w.complete, isTrue);
      expect(Wealth.of(stock, (k) => k == 24 ? 120 : null).complete, isFalse);
    });
  });

  group('shield', () {
    final f = FakeBackend(signedInAs: Role.owner, showcase: true, openTools: true);
    final sales = f.salesT.values, buys = f.purchasesT.values;
    test('sold and bought of a month are the figures of the purchases tab', () {
      final ym = f.clock.today().substring(0, 7);
      final cmp = monthCompare(sales.where((s) => s.counts).map((s) => s.monthSale), buys.where((p) => p.deletedAt == null).map((p) => p.input), ym);
      final s = Shield.of(sales, buys, (d) => d.startsWith(ym), 120);
      expect(s.lines, isNotEmpty);
      expect(s.lines.fold(0.0, (a, l) => a + l.sold), closeTo(cmp.soldW, 1e-6));
      expect(s.lines.fold(0.0, (a, l) => a + l.bought), closeTo(cmp.boughtW, 1e-6));
    });
    test('gold of another karat replaces by its pure weight', () {
      final sale = sales.firstWhere((s) => s.karat == 21).copyWith(weight: 80, price: 100, date: '2026-01-05');
      final all = Shield.of([sale], const [], (_) => true, 120);
      expect(all.needPure, closeTo(70, 1e-9));
      expect(all.costAtSale, closeTo(8000, 1e-6));
      expect(all.costToday, closeTo(8400, 1e-6));
      expect(all.change, closeTo(400, 1e-6));
      expect(Shield.of([sale], const [], (d) => d == '2026-01-06', 120).needPure, 0);
      expect(Shield.of([sale], const [], (_) => true, null).change, isNull);
    });
  });

  test('slow pieces: counted by calendar day, oldest first', () {
    ShopPiece p(String id, DateTime at) => ShopPiece(id: id, number: 1, name: id, category: PieceCategory.rings, karat: 21, weight: 2, createdAt: at);
    final now = DateTime(2026, 12, 26, 1);
    final r = stalePieces([p('new', DateTime(2026, 12, 25)), p('edge', DateTime(2026, 9, 27, 23)), p('old', DateTime(2026, 1, 1))], now, 90);
    expect([for (final x in r) (x.piece.id, x.days)], [('old', 359), ('edge', 90)]);
  });

  test('best customers: deleted and returned sales out, from the first day asked', () {
    Sale s(String id, String? who, String date, double usd, {DateTime? deleted, DateTime? returned}) =>
        Sale(id: id, date: date, karat: 21, price: 100, weight: 1.5, receivedUsd: usd, customerId: who, deletedAt: deleted, returnedAt: returned);
    final t = DateTime(2026);
    final sales = [s('1', 'a', '2026-02-01', 100), s('2', 'a', '2025-12-31', 900), s('3', 'b', '2026-03-01', 150), s('4', 'b', '2026-03-02', 500, deleted: t), s('5', 'a', '2026-03-02', 500, returned: t), s('6', null, '2026-03-02', 999)];
    final cs = [for (final id in ['a', 'b', 'c']) Customer(id: id, name: id, phone: '')];
    expect([for (final w in bestCustomers(cs, sales, since: '2026-01-01')) (w.customer.id, w.usd, w.count, w.last)], [('b', 150.0, 1, '2026-03-01'), ('a', 100.0, 1, '2026-02-01')]);
    expect(bestCustomers(cs, sales).first.usd, 1000);
  });

  test('a yearly day comes back next year; 29 February on 1 March', () {
    Occasion o(int m, int d) => Occasion(id: '1', customerId: 'c', kind: OccasionKind.birthday, month: m, day: d);
    final today = DateTime(2026, 12, 26);
    expect(o(12, 26).daysLeft(today), 0);
    expect(o(12, 25).daysLeft(today), 364);
    expect(o(1, 1).daysLeft(today), 6);
    expect(o(2, 29).daysLeft(DateTime(2027, 2, 27)), 2);
    expect(Occasion.fromRow(o(2, 29).toRow()).day, 29);
  });

  test('a target is reached from its own side only', () {
    final down = PriceTarget.create(karat: 21, down: true, usd: 120), up = PriceTarget.create(karat: 21, down: false, usd: 120);
    expect([down.reachedBy(120), down.reachedBy(120.01), up.reachedBy(120), up.reachedBy(119.99)], [true, false, true, false]);
    final back = PriceTarget.fromRow(down.copyWith(hitAt: DateTime.utc(2026, 12, 26)).toJson());
    expect((back.karat, back.down, back.usd, back.hitAt), (21, true, 120.0, DateTime.utc(2026, 12, 26)));
  });

  test('records of the tools: the owner alone, and they follow the customer', () async {
    final f = FakeBackend(showcase: true, signedInAs: Role.owner);
    expect((await f.diamond.watchOccasions().first).length, 5); // 4 customers' and the shop's own
    f.customersT.remove('c1');
    f.changed();
    expect((await f.diamond.watchOccasions().first).length, 4);
    final t = PriceTarget.create(karat: 18, down: true, usd: 80);
    await f.diamond.saveTarget(t);
    expect((await f.diamond.watchTargets().first).map((x) => x.id), contains(t.id));
    await f.diamond.deleteTarget(t.id);
    expect((await f.diamond.watchTargets().first).map((x) => x.id), isNot(contains(t.id)));
    final sales = FakeBackend(showcase: true, signedInAs: Role.sales);
    expect(await sales.diamond.watchTargets().first, isEmpty);
    await expectLater(sales.diamond.saveTarget(t), throwsA(isA<DataException>()));
  });

  test('WhatsApp number of the shop\'s country', () {
    addTearDown(() => Terms.saudi = false);
    Terms.saudi = true;
    expect(waPhone('0551234567'), '966551234567');
    Terms.saudi = false;
    expect(waPhone('0933123456'), '963933123456');
  });
}
