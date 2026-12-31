import 'package:gold_shop_app/data/data.dart';

int _cg(double g) => jsRound(g * 100).toInt();

typedef ToolGrams = ({double out, double back});

const ToolGrams noToolGrams = (out: 0, back: 0);

/// Grams of one karat, split into the parts of the formula.
class StockLine {
  const StockLine({required this.karat, required this.opening, required this.purchased, required this.sold, this.moved = 0, this.toWorkshop = 0, this.fromWorkshop = 0});
  final int karat;
  final double opening;
  final double purchased;
  final double sold;

  /// Grams moved between branches: in (+), out (−).
  final double moved;

  /// Gold handed to workshops (−) and finished work received back (+).
  final double toWorkshop, fromWorkshop;

  /// opening + purchases − sales (± moved, − to workshops + from workshops),
  /// summed in integer centigrams.
  double get current =>
      (_cg(opening) + _cg(purchased) - _cg(sold) + _cg(moved) - _cg(toWorkshop) + _cg(fromWorkshop)) / 100;
}

/// Per-karat stock: opening + purchases − sales, with the workshop's gold taken
/// out and its finished work added (grams); returned sales are back in stock.
StockLine stockLine(int karat, {required double opening, required Iterable<Purchase> purchases, required Iterable<Sale> sales, double moved = 0, ToolGrams tools = noToolGrams}) {
  final pin = purchases.where((p) => p.karat == karat && p.deletedAt == null).fold<int>(0, (a, p) => a + _cg(p.weight));
  final out = sales.where((s) => s.karat == karat && s.counts).fold<int>(0, (a, s) => a + _cg(s.weight));
  return StockLine(karat: karat, opening: opening, purchased: pin / 100, sold: out / 100, moved: moved, toWorkshop: tools.out, fromWorkshop: tools.back);
}

List<StockLine> stockLines({
  required Map<int, double> opening,
  required Iterable<Purchase> purchases,
  required Iterable<Sale> sales,
  double Function(int karat)? moved,
  ToolGrams Function(int karat)? tools,
}) => [for (final k in karats) stockLine(k, opening: opening[k] ?? 0, purchases: purchases, sales: sales, moved: moved?.call(k) ?? 0, tools: tools?.call(k) ?? noToolGrams)];

/// Workshop grams of [karat] from the records themselves: gold handed to
/// workshops and finished work received.
ToolGrams toolGramsOf(int karat, {Iterable<WorkshopMove> moves = const []}) {
  var out = 0, back = 0;
  for (final m in moves) {
    if (m.deletedAt != null || m.karat != karat) continue;
    if (m.kind == MoveKind.goldOut) out += _cg(m.weight);
    if (m.kind == MoveKind.workIn) back += _cg(m.weight);
  }
  return (out: out / 100, back: back / 100);
}
