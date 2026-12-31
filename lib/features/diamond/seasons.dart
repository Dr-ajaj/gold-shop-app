/// «بوصلة المواسم»: what was sold in the last season. It only reads the shop's
/// records.
library;

import 'package:gold_shop_app/data/data.dart';

import '../settings/domain/stock_logic.dart';

DateTime _day(String s) => DateTime.parse('${s}T00:00:00Z');

class SeasonReport {
  const SeasonReport({required this.grams, required this.count, required this.byKarat, required this.names, required this.usualPerDay, required this.days});

  factory SeasonReport.of(Iterable<Sale> sales, SeasonDays when) {
    final before = isoDate(_day(when.from).subtract(const Duration(days: 60)));
    final byKarat = <int, int>{}, names = <String, int>{};
    var cg = 0, count = 0, usual = 0;
    final usualDays = <String>{};
    for (final s in sales) {
      if (!s.counts) continue;
      final w = (s.weight * 100).round();
      if (when.has(s.date)) {
        cg += w;
        count++;
        byKarat[s.karat] = (byKarat[s.karat] ?? 0) + w;
        final name = s.note.trim();
        if (name.isNotEmpty) names[name] = (names[name] ?? 0) + w;
      } else if (s.date.compareTo(before) >= 0 && s.date.compareTo(when.from) < 0) {
        usual += w;
        usualDays.add(s.date);
      }
    }
    final top = [for (final e in names.entries) (e.key, e.value / 100)]..sort((a, b) => b.$2.compareTo(a.$2));
    return SeasonReport(
      grams: cg / 100,
      count: count,
      byKarat: {for (final k in karatsWith(byKarat.keys)) if (byKarat[k] case final g?) k: g / 100},
      names: top.take(6).toList(),
      // Days with sales, so a shop that joined just before is not halved.
      usualPerDay: usualDays.isEmpty ? null : usual / 100 / usualDays.length,
      days: when.length,
    );
  }

  final double grams;
  final int count, days;
  final Map<int, double> byKarat;

  /// The six names that sold most, by grams.
  final List<(String, double)> names;

  /// Grams a working day of the two months before; null = none recorded.
  final double? usualPerDay;

  /// How many times an ordinary day's grams a day of the season sold.
  double? get times => usualPerDay == null || !(usualPerDay! > 0) ? null : grams / days / usualPerDay!;
}

/// What to have ready: last season's grams against the stock now.
List<({int karat, double sold, double have, double need})> seasonNeeds(SeasonReport r, Iterable<StockLine> stock) => [
  for (final e in r.byKarat.entries)
    if (stock.where((l) => l.karat == e.key).firstOrNull?.current ?? 0 case final have)
      (karat: e.key, sold: e.value, have: have, need: e.value > have ? ((e.value - (have > 0 ? have : 0)) * 100).round() / 100 : 0),
];
