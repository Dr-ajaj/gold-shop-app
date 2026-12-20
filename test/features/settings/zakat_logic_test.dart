import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/settings/domain/zakat_logic.dart';

void main() {
  test('below nisab: no zakat', () {
    final r = computeZakat({21: 90}); // 78.75 pure
    expect(r.reachesNisab, isFalse);
    expect(r.zakatPureGrams, 0);
    expect(r.missingForNisab, closeTo(6.25, 1e-9));
  });

  test('mixed karats over nisab: 2.5% of pure grams + value', () {
    final r = computeZakat({24: 50, 21: 80, 18: 40}, usdPerPureGram: 100);
    // 50 + 70 + 30 = 150 pure
    expect(r.pureGrams, closeTo(150, 1e-9));
    expect(r.zakatPureGrams, closeTo(3.75, 1e-9));
    expect(r.zakatUsd, closeTo(375, 1e-9));
  });

  test('exactly the nisab counts', () {
    expect(computeZakat({24: 85}).reachesNisab, isTrue);
  });

  test('hawl: 354 days from the start date', () {
    final since = DateTime(2026, 1, 1);
    expect(zakatDueDate(since), DateTime(2026, 12, 21));
    expect(zakatDaysLeft(since, DateTime(2026, 12, 20)), 1);
    expect(zakatDaysLeft(since, DateTime(2026, 12, 25)), -4);
  });
}
