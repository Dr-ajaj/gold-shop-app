/// Pure monthly figures of the التقارير tab (all maths from gold_core).
library;

import '../../data/data.dart';
import '../export/export_models.dart';

/// "كانون ٢" style short month names of the chart.
String shortMonth(int m) => Terms.english ? monthsAr[m - 1].substring(0, 3) : switch (m) {
      1 => tx('كانون ٢', 'يناير'),
      10 => tx('تشرين ١', 'أكتوبر'),
      11 => tx('تشرين ٢', 'نوفمبر'),
      12 => tx('كانون ١', 'ديسمبر'),
      _ => monthsAr[m - 1],
    };

String monthLabel(String ym) {
  final p = ym.split('-').map(int.parse).toList();
  return '${monthsAr[p[1] - 1]} ${p[0]}';
}

/// `ym` moved by [delta] months.
String ymShift(String ym, int delta) {
  final p = ym.split('-').map(int.parse).toList();
  final d = DateTime(p[0], p[1] + delta, 1);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

class KaratRank {
  const KaratRank(this.karat, this.totals);
  final int karat;
  final SaleTotals totals;
}

class ItemRank {
  const ItemRank(this.name, this.totals);
  final String name;
  final SaleTotals totals;
}

class MonthReport {
  const MonthReport({
    required this.ym,
    required this.totals,
    required this.expenses,
    required this.compare,
    required this.karats,
    required this.items,
  });
  final String ym;
  final SaleTotals totals;

  /// Month expenses ($) — deducted from the $ profit only.
  final double expenses;
  final MonthCompare compare;
  final List<KaratRank> karats;
  final List<ItemRank> items;

  double get net => totals.net;
  double get grossProfit => totals.profit;

  /// الربح بعد خصم المصاريف $ (never touches the grams).
  double get profitAfterExpenses => totals.profit - expenses;
}

MonthReport monthReport(ExportData data, String ym) {
  final s = data.sales.where((x) => x.ym == ym).toList();
  final byK = <int, List<Sale>>{};
  final byI = <String, List<Sale>>{};
  for (final x in s) {
    (byK[x.karat] ??= []).add(x);
    (byI[x.itemLabel] ??= []).add(x);
  }
  final karats = [for (final e in byK.entries) KaratRank(e.key, totals(e.value.map((x) => x.input)))]
    ..sort((a, b) => b.totals.weight.compareTo(a.totals.weight));
  final items = [for (final e in byI.entries) ItemRank(e.key, totals(e.value.map((x) => x.input)))]
    ..sort((a, b) {
      final c = b.totals.count.compareTo(a.totals.count);
      return c != 0 ? c : b.totals.net.compareTo(a.totals.net);
    });
  return MonthReport(
    ym: ym,
    totals: totals(s.map((x) => x.input)),
    expenses: data.expenses.where((e) => e.date.startsWith(ym)).fold(0.0, (a, e) => a + e.amountUsd),
    compare: monthCompare(data.sales.map((x) => x.monthSale), data.purchases.map((x) => x.input), ym),
    karats: karats,
    items: items.take(5).toList(),
  );
}

/// Net grams of the 6 months ending at [ym], oldest first.
List<({String ym, double net})> lastSixMonths(ExportData data, String ym) => [
      for (var i = 5; i >= 0; i--)
        (
          ym: ymShift(ym, -i),
          net: totals(data.sales.where((x) => x.ym == ymShift(ym, -i)).map((x) => x.input)).net,
        ),
    ];
