import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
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
}
