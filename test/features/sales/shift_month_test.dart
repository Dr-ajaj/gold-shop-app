import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';

void main() {
  test('month arrows move one month each way (the «صافي» bar)', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final today = c.read(todayProvider);
    final sel = c.read(selDateProvider.notifier);
    final ym = DateTime.parse(today);
    String m(int d) {
      final x = DateTime(ym.year, ym.month + d, 1);
      return '${x.year}-${x.month.toString().padLeft(2, '0')}';
    }

    sel.shiftMonth(-1);
    expect(c.read(selDateProvider), '${m(-1)}-01');
    sel.shiftMonth(-1);
    expect(c.read(selDateProvider), '${m(-2)}-01');
    sel.shiftMonth(1);
    expect(c.read(selDateProvider), '${m(-1)}-01');
    sel.shiftMonth(1);
    expect(c.read(selDateProvider), today);
  });
}
