/// «الجرد» of an exported period (sample account): per karat what the period
/// opened with, what came in, what went out and what it closed with.
library;

import '../../data/data.dart';

class StockRow {
  const StockRow(this.karat, this.opening, this.added, this.removed, this.closing);
  final int karat;
  final double opening, added, removed, closing;
}

class StockClient {
  const StockClient(this.name, this.phone, this.sales);
  final String name;
  final String phone;

  /// Their sales of the period.
  final List<Sale> sales;
}

class StockPeriod {
  const StockPeriod({required this.branch, required this.rows, required this.movements, required this.clients});
  final String branch;
  final List<StockRow> rows;

  /// Oldest first.
  final List<Movement> movements;
  final List<StockClient> clients;
}

int _cg(double g) => (g * 100).round();

/// Stock of `from..to` as the screen is showing it; [clients] are those with
/// sales in the period.
StockPeriod stockPeriod(BranchStore store, String from, String to, List<StockClient> clients) {
  // Changes of the opening grams are part of the opening, not of the period.
  final all = [for (final m in store.movements(store.view)) if (m.kind != MovementKind.opening) m].reversed.toList();
  final rows = <StockRow>[];
  for (final k in karatsWith([...store.opening.keys, for (final m in all) m.karat])) {
    var opening = _cg(store.opening[k] ?? 0), added = 0, removed = 0;
    for (final m in all.where((m) => m.karat == k)) {
      final g = _cg(m.grams);
      if (m.date.compareTo(from) < 0) {
        opening += g;
      } else if (m.date.compareTo(to) <= 0) {
        g > 0 ? added += g : removed -= g;
      }
    }
    if (opening != 0 || added != 0 || removed != 0) {
      rows.add(StockRow(k, opening / 100, added / 100, removed / 100, (opening + added - removed) / 100));
    }
  }
  return StockPeriod(
    branch: store.view == null ? 'كل الأفرع' : store.names[store.view]!,
    rows: rows,
    movements: [for (final m in all) if (m.date.compareTo(from) >= 0 && m.date.compareTo(to) <= 0) m],
    clients: clients,
  );
}
