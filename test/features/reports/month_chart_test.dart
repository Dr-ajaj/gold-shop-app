import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/reports/month_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../export/seed.dart';

void main() {
  const p = MonthChartPainter;
  // Text tops are painted at `y - height * .78`; 10 px digits are ~12–14 high.
  const labelHeight = 14.0;
  const monthTop = MonthChartPainter.monthRow - labelHeight * .78;

  final mixes = <String, List<double>>{
    'all positive': [1.2, 3.4, 0.5, 2.25, 4, 0.1],
    'all zero': [0, 0, 0, 0, 0, 0],
    'all negative': [-1, -234.6976, -3, -0.2, -12, -5],
    'mixed (iPad bug)': [12.5, -234.6976, 0, 40.1, -3, 7],
    'tiny negative, big positive': [500, -0.01, 0, 0, 1, 2],
    'big negative, tiny positive': [0.01, -900, 0, 0, 0, 0],
  };

  for (final e in mixes.entries) {
    test('${e.key}: bars and value labels stay above the month row', () {
      final g = MonthChartPainter.geometry(e.value);
      expect(g.scale, greaterThan(0), reason: '$p');
      for (final v in e.value) {
        final bh = v == 0 ? 0.0 : (v.abs() * g.scale).clamp(2.0, double.infinity);
        if (v >= 0) {
          final top = g.zero - bh;
          expect(top, greaterThanOrEqualTo(MonthChartPainter.plotTop - 1e-9));
          expect(top - 6 - labelHeight * .78, greaterThanOrEqualTo(0), reason: 'positive label inside the chart');
        } else {
          final bottom = g.zero + bh;
          expect(bottom, lessThanOrEqualTo(MonthChartPainter.negBottom + 1e-9));
          final labelBottom = bottom + 13 - labelHeight * .78 + labelHeight;
          expect(labelBottom, lessThan(monthTop), reason: 'negative label never touches the month name');
        }
      }
      // Negatives draw downward from the zero line.
      if (e.value.any((v) => v < 0)) expect(g.zero, lessThan(MonthChartPainter.negBottom));
    });
  }

  test('values use 2 decimals', () {
    expect(chartValue(-234.6976), '-234.70');
    expect(chartValue(2.2517), '2.25');
    expect(chartValue(0), '0');
    expect(chartValue(-0.001), '0.00');
  });

  testWidgets('chart paints every mix without overflow', (tester) async {
    final shop = testShop();
    for (final vals in mixes.values) {
      final months = [for (var i = 0; i < 6; i++) (ym: '2026-${(11 - i).toString().padLeft(2, '0')}', net: vals[i])];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(shop.colors),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SizedBox(width: 340, child: MonthChart(months: months, selected: '2026-11', onSelect: (_) {})),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
