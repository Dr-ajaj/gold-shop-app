import 'package:gold_shop_app/data/data.dart';

int _cg(double g) => jsRound(g * 100).toInt();

/// Workshop and repair grams of one karat (the Saudi base; zero elsewhere).
typedef ToolGrams = ({double out, double back, double repair});

const ToolGrams noToolGrams = (out: 0, back: 0, repair: 0);

/// Grams of one karat, split into the parts of the formula.
class StockLine {
  const StockLine({required this.karat, required this.opening, required this.purchased, required this.sold, this.moved = 0, this.toWorkshop = 0, this.fromWorkshop = 0, this.repairGold = 0});
  final int karat;
  final double opening;
  final double purchased;
  final double sold;

  /// Grams moved between branches: in (+), out (−).
  final double moved;

  /// Gold handed to workshops (−), finished work received back (+), shop gold
  /// put into repairs (−). The Saudi base only.
  final double toWorkshop, fromWorkshop, repairGold;

  /// opening + purchases − sales (± moved, − to workshops + from workshops −
  /// repair gold), summed in integer centigrams like the prototype.
  double get current =>
      (_cg(opening) + _cg(purchased) - _cg(sold) + _cg(moved) - _cg(toWorkshop) + _cg(fromWorkshop) - _cg(repairGold)) / 100;
}

/// Per-karat stock: opening + purchases − sales (grams); returned sales are back in stock.
StockLine stockLine(int karat, {required double opening, required Iterable<Purchase> purchases, required Iterable<Sale> sales, double moved = 0, ToolGrams tools = noToolGrams}) {
  final pin = purchases.where((p) => p.karat == karat && p.deletedAt == null).fold<int>(0, (a, p) => a + _cg(p.weight));
  final out = sales.where((s) => s.karat == karat && s.counts).fold<int>(0, (a, s) => a + _cg(s.weight));
  return StockLine(karat: karat, opening: opening, purchased: pin / 100, sold: out / 100, moved: moved, toWorkshop: tools.out, fromWorkshop: tools.back, repairGold: tools.repair);
}

/// The karats of the stock: the five, and any other the shop holds or sold.
List<int> stockKarats({required Map<int, double> opening, required Iterable<Purchase> purchases, required Iterable<Sale> sales, Iterable<int> more = const []}) => karatsWith([
  for (final e in opening.entries) if (e.value != 0) e.key,
  for (final p in purchases) if (p.deletedAt == null) p.karat,
  for (final s in sales) if (s.counts) s.karat,
  ...more,
]);

List<StockLine> stockLines({
  required Map<int, double> opening,
  required Iterable<Purchase> purchases,
  required Iterable<Sale> sales,
  double Function(int karat)? moved,
  ToolGrams Function(int karat)? tools,
  Iterable<int>? more,
}) => [for (final k in stockKarats(opening: opening, purchases: purchases, sales: sales, more: more ?? const [])) stockLine(k, opening: opening[k] ?? 0, purchases: purchases, sales: sales, moved: moved?.call(k) ?? 0, tools: tools?.call(k) ?? noToolGrams)];

/// Workshop and repair grams of [karat] from the records themselves (the
/// Saudi base): gold handed to workshops, finished work received, and shop
/// gold put into repairs. Same sums as `BranchStore.tools`.
ToolGrams toolGramsOf(int karat, {Iterable<WorkshopMove> moves = const [], Iterable<ShopOrder> orders = const []}) {
  var out = 0, back = 0, repair = 0;
  for (final m in moves) {
    if (m.deletedAt != null || m.karat != karat) continue;
    if (m.kind == MoveKind.goldOut) out += _cg(m.weight);
    if (m.kind == MoveKind.workIn) back += _cg(m.weight);
  }
  for (final o in orders) {
    if (o.deletedAt != null || o.kind != OrderKind.repair || o.addedKarat != karat || !(o.addedWeight > 0)) continue;
    repair += _cg(o.addedWeight);
  }
  return (out: out / 100, back: back / 100, repair: repair / 100);
}
