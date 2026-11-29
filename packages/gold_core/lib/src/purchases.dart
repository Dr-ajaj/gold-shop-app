/// Purchases and the monthly sold-vs-bought comparison (port of monthCompare).
/// All weights are decimal grams here — nothing is converted to centi-grams,
/// exactly like the original.
library;

class PurchaseInput {
  const PurchaseInput({
    required this.date,
    required this.price,
    required this.weight,
    this.total,
  });

  /// ISO date `yyyy-mm-dd`.
  final String date;
  final double price;
  final double weight;

  /// Stored total; when missing / not finite, price × weight is used.
  final double? total;

  double get totalOrComputed => (total != null && total!.isFinite) ? total! : price * weight;
}

double purchaseTotal(double price, double weight) => price * weight;

/// A sale as seen by [monthCompare] (only date, weight, received matter).
class MonthSale {
  const MonthSale({required this.date, required this.weight, required this.received});
  final String date;
  final double weight;
  final double received;
}

class MonthCompare {
  const MonthCompare({
    required this.salesCount,
    required this.purchCount,
    required this.soldW,
    required this.received,
    required this.boughtW,
    required this.boughtV,
    required this.avg,
    required this.diff,
  });
  final int salesCount;
  final int purchCount;
  final double soldW;
  final double received;
  final double boughtW;
  final double boughtV;

  /// Weighted average purchase price per gram; null when nothing bought.
  final double? avg;

  /// boughtW − soldW (grams).
  final double diff;

  /// Extra profit from the compensation difference (same as [diff]).
  double get extra => diff;
}

/// [ym] is `yyyy-mm`.
MonthCompare monthCompare(
  Iterable<MonthSale> sales,
  Iterable<PurchaseInput> purchases,
  String ym,
) {
  String m(String d) => d.length >= 7 ? d.substring(0, 7) : d;
  final s = sales.where((x) => m(x.date) == ym).toList();
  final p = purchases.where((x) => m(x.date) == ym).toList();
  final soldW = s.fold(0.0, (a, x) => a + x.weight);
  final received = s.fold(0.0, (a, x) => a + x.received);
  final boughtW = p.fold(0.0, (a, x) => a + x.weight);
  final boughtV = p.fold(0.0, (a, x) => a + x.totalOrComputed);
  final avg = boughtW > 0 ? boughtV / boughtW : null;
  return MonthCompare(
    salesCount: s.length,
    purchCount: p.length,
    soldW: soldW,
    received: received,
    boughtW: boughtW,
    boughtV: boughtV,
    avg: avg,
    diff: boughtW - soldW,
  );
}
