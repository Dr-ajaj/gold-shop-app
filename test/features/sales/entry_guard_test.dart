import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/entry_guard.dart';

void main() {
  const today = KaratPrice(usdBuy: 100, usdSell: 102);

  test('a price within ten percent of today is not questioned', () {
    expect(farFromToday(100, today), isNull);
    expect(farFromToday(90, today), isNull);
    expect(farFromToday(112, today), isNull);
    expect(farFromToday(50, null), isNull);
  });

  test('a price further away is measured from the nearer side', () {
    expect(farFromToday(89, today), 100);
    expect(farFromToday(113, today), 102);
  });

  test('a weight is questioned above twice the heaviest of 90 days', () {
    final history = [for (var i = 0; i < 20; i++) ('2026-12-01', 10.0 + i), ('2026-01-01', 500.0)];
    final u = usualWeight(history, '2026-12-26');
    expect(u.heaviest, 29);
    expect(u.limit, 58);
  });

  test('a new shop is only asked above 200 g', () {
    expect(usualWeight(const [], '2026-12-26').limit, 200);
    expect(usualWeight(const [('2026-12-20', 5.0)], '2026-12-26').limit, 200);
    expect(usualWeight(const [('2026-12-20', 150.0)], '2026-12-26').limit, 300);
  });
}
