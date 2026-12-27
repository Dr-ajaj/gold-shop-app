/// «دراسة الجدوى»: how many grams a month carry the shop's expenses, and
/// whether a new branch would. It only reads the shop's records.
library;

import 'package:gold_shop_app/data/data.dart';

/// Averages of the full months the shop has worked, three at most.
class ShopPace {
  const ShopPace({required this.months, required this.expensesUsd, required this.grams, required this.profitPerGram});

  factory ShopPace.of(Iterable<Sale> sales, Iterable<Expense> expenses, String today) {
    String back(int n) {
      final m = int.parse(today.substring(0, 4)) * 12 + int.parse(today.substring(5, 7)) - 1 - n;
      return '${m ~/ 12}-${'${m % 12 + 1}'.padLeft(2, '0')}';
    }

    final kept = [for (final s in sales) if (s.counts) s];
    final months = [for (var i = 1; i <= 3; i++) if (kept.any((s) => s.date.startsWith(back(i)))) back(i)];
    bool inside(String d) => months.contains(d.substring(0, 7));
    var grams = 0.0, profit = 0.0;
    for (final s in kept) {
      if (!inside(s.date)) continue;
      final net = s.input.calc_.net;
      if (!net.isFinite) continue;
      grams += s.weight;
      profit += net * s.price;
    }
    final n = months.isEmpty ? 1 : months.length;
    return ShopPace(
      months: months.length,
      expensesUsd: expenses.where((e) => inside(e.date)).fold<double>(0, (a, e) => a + e.amountUsd) / n,
      grams: grams / n,
      profitPerGram: grams > 0 ? profit / grams : 0,
    );
  }

  /// Full months read; 0 = nothing to go by yet.
  final int months;
  final double expensesUsd, grams;

  /// Net profit (after the making charge) of a sold gram, USD.
  final double profitPerGram;
}

/// Money in and out of a month at [grams] sold.
class Study {
  const Study({required this.expensesUsd, required this.profitPerGram, required this.grams, this.setupUsd = 0});
  final double expensesUsd, profitPerGram, grams, setupUsd;

  /// Grams a month that pay the expenses; null = never at this profit.
  double? get needGrams => profitPerGram > 0 ? expensesUsd / profitPerGram : null;
  double get monthUsd => grams * profitPerGram - expensesUsd;

  /// Months until the setup money is back; null = never.
  int? get paybackMonths => setupUsd > 0 && monthUsd > 0 ? (setupUsd / monthUsd).ceil() : null;
}
