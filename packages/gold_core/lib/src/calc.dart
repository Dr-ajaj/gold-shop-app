/// Sale formulas (port of calc / enrich / totals / sumWeights).
library;

import 'js_num.dart';

/// Result of [calc] — same field names as the JS original.
class SaleCalc {
  const SaleCalc({
    required this.base,
    required this.grossUSD,
    required this.sellPerGram,
    required this.markupPerGram,
    required this.grossGrams,
    required this.fee,
    required this.feeGrams,
    required this.net,
  });

  /// price × weight ($).
  final double base;

  /// received − base ($).
  final double grossUSD;

  /// received ÷ weight ($/g).
  final double sellPerGram;

  /// sellPerGram − price ($/g).
  final double markupPerGram;

  /// grossUSD ÷ price (g).
  final double grossGrams;

  /// Fee per gram actually applied (0 when missing / not positive).
  final double fee;

  /// weight × fee (g).
  final double feeGrams;

  /// grossGrams − feeGrams (g) — the net profit in grams.
  final double net;
}

/// calc(price, weight, received, fee) — exact port.
SaleCalc calc(double price, double weight, double received, [double? fee]) {
  final base = price * weight;
  final grossUSD = received - base;
  final sellPerGram = received / weight;
  final markupPerGram = sellPerGram - price;
  final grossGrams = grossUSD / price;
  final f = (jsIsFinite(fee) && fee! > 0) ? fee : 0.0;
  final feeGrams = weight * f;
  final net = grossGrams - feeGrams;
  return SaleCalc(
    base: base,
    grossUSD: grossUSD,
    sellPerGram: sellPerGram,
    markupPerGram: markupPerGram,
    grossGrams: grossGrams,
    fee: f,
    feeGrams: feeGrams,
    net: net,
  );
}

/// Sums weights as integer centi-grams, then back to grams.
double sumWeights(Iterable<double> grams) =>
    grams.fold<int>(0, (a, g) => a + jsRound(g * 100).toInt()) / 100;

/// Minimal sale input needed by the formulas.
class SaleInput {
  const SaleInput({
    required this.price,
    required this.weight,
    required this.received,
    this.fee = 0,
  });
  final double price;
  final double weight;
  final double received;
  final double fee;

  SaleCalc get calc_ => calc(price, weight, received, fee);
}

/// Totals over a list of sales (port of `totals`).
class SaleTotals {
  const SaleTotals({
    required this.count,
    required this.weight,
    required this.received,
    required this.base,
    required this.profit,
    required this.grossGrams,
    required this.feeGrams,
    required this.net,
  });
  final int count;

  /// Centi-gram exact sum of weights.
  final double weight;
  final double received;
  final double base;

  /// Sum of grossUSD.
  final double profit;
  final double grossGrams;
  final double feeGrams;
  final double net;
}

SaleTotals totals(Iterable<SaleInput> list) {
  final r = list.map((s) => (s, s.calc_)).toList();
  double sum(double Function((SaleInput, SaleCalc) x) f) => r.fold(0.0, (a, x) => a + f(x));
  double finite(double v) => v.isFinite ? v : 0;
  return SaleTotals(
    count: r.length,
    weight: sumWeights(r.map((x) => x.$1.weight)),
    received: sum((x) => x.$1.received),
    base: sum((x) => x.$2.base),
    profit: sum((x) => x.$2.grossUSD),
    grossGrams: sum((x) => finite(x.$2.grossGrams)),
    feeGrams: sum((x) => finite(x.$2.feeGrams)),
    net: sum((x) => finite(x.$2.net)),
  );
}
