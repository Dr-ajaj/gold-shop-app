import 'package:gold_shop_app/data/data.dart';

int _cg(double g) => jsRound(g * 100).toInt();

/// Grams of one karat, split into the three parts of the formula.
class StockLine {
  const StockLine({required this.karat, required this.opening, required this.purchased, required this.sold, this.moved = 0});
  final int karat;
  final double opening;
  final double purchased;
  final double sold;

  /// Grams moved between branches: in (+), out (−).
  final double moved;

  /// opening + purchases − sales, summed in integer centigrams like the prototype.
  double get current => (_cg(opening) + _cg(purchased) - _cg(sold) + _cg(moved)) / 100;
}

/// Per-karat stock: opening + purchases − sales (grams); returned sales are back in stock.
StockLine stockLine(int karat, {required double opening, required Iterable<Purchase> purchases, required Iterable<Sale> sales, double moved = 0}) {
  final pin = purchases.where((p) => p.karat == karat && p.deletedAt == null).fold<int>(0, (a, p) => a + _cg(p.weight));
  final out = sales.where((s) => s.karat == karat && s.counts).fold<int>(0, (a, s) => a + _cg(s.weight));
  return StockLine(karat: karat, opening: opening, purchased: pin / 100, sold: out / 100, moved: moved);
}

List<StockLine> stockLines({
  required Map<int, double> opening,
  required Iterable<Purchase> purchases,
  required Iterable<Sale> sales,
  double Function(int karat)? moved,
}) => [for (final k in karats) stockLine(k, opening: opening[k] ?? 0, purchases: purchases, sales: sales, moved: moved?.call(k) ?? 0)];
