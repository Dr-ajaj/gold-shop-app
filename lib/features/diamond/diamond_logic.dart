/// Figures of the diamond package's tools. They only read the shop's records
/// and today's prices: the base calculation, the month comparison and the
/// stock formula stay exactly as they are.
library;

import 'package:gold_shop_app/data/data.dart';

import '../settings/domain/stock_logic.dart';

/// Grams of [karat] as grams of pure gold (24).
double pureGrams(double grams, int karat) => grams * karat / 24;

// ------------------------------------------------------- ميزان الثروة

class WealthLine {
  const WealthLine({required this.karat, required this.grams, required this.usdPerGram});
  final int karat;
  final double grams;

  /// Null = no price for this karat now.
  final double? usdPerGram;
  double get usd => grams * (usdPerGram ?? 0);
}

/// The stock at today's price, karats that hold nothing left out.
class Wealth {
  const Wealth(this.lines);

  factory Wealth.of(Iterable<StockLine> stock, double? Function(int karat) price) => Wealth([
    for (final l in stock)
      if (l.current > 0) WealthLine(karat: l.karat, grams: l.current, usdPerGram: price(l.karat)),
  ]);

  final List<WealthLine> lines;
  double get usd => lines.fold(0, (a, l) => a + l.usd);
  double get pure => lines.fold(0, (a, l) => a + pureGrams(l.grams, l.karat));

  /// Every karat has a price: [usd] is the whole value.
  bool get complete => lines.every((l) => l.usdPerGram != null);
}

// -------------------------------------------------------- الدرع الذهبي

class ShieldLine {
  const ShieldLine({required this.karat, required this.sold, required this.bought});
  final int karat;
  final double sold, bought;

  /// Grams still to buy (+), or bought beyond what was sold (−).
  double get need => sold - bought;
}

/// Gold to buy so that what was sold in a period is replaced.
class Shield {
  const Shield({required this.lines, required this.needPure, required this.soldPureUsd, required this.todayPureUsd});

  /// [inPeriod] takes a record's `yyyy-mm-dd`; [pureUsd] is today's price of a
  /// gram of 24, on the side the shop's own sales start from.
  factory Shield.of(Iterable<Sale> sales, Iterable<Purchase> purchases, bool Function(String date) inPeriod, double? pureUsd) {
    final sold = <int, double>{}, bought = <int, double>{};
    var soldPure = 0.0, soldUsd = 0.0, boughtPure = 0.0;
    for (final s in sales) {
      if (!s.counts || !inPeriod(s.date)) continue;
      sold[s.karat] = (sold[s.karat] ?? 0) + s.weight;
      soldPure += pureGrams(s.weight, s.karat);
      soldUsd += s.price * s.weight;
    }
    for (final p in purchases) {
      if (p.deletedAt != null || !inPeriod(p.date)) continue;
      bought[p.karat] = (bought[p.karat] ?? 0) + p.weight;
      boughtPure += pureGrams(p.weight, p.karat);
    }
    final need = soldPure - boughtPure;
    return Shield(
      lines: [
        for (final k in karatsWith([...sold.keys, ...bought.keys]))
          if (sold[k] != null || bought[k] != null) ShieldLine(karat: k, sold: sold[k] ?? 0, bought: bought[k] ?? 0),
      ],
      needPure: need > .005 ? need : 0,
      soldPureUsd: soldPure > 0 ? soldUsd / soldPure : null,
      todayPureUsd: pureUsd,
    );
  }

  final List<ShieldLine> lines;

  /// Grams of 24 to buy, all karats weighed together; 0 = replaced in full.
  final double needPure;

  /// Average gold price of the sales, USD per gram of 24.
  final double? soldPureUsd;
  final double? todayPureUsd;

  double? get costToday => todayPureUsd == null ? null : needPure * todayPureUsd!;
  double? get costAtSale => soldPureUsd == null ? null : needPure * soldPureUsd!;

  /// What waiting has cost (+) or saved (−) so far.
  double? get change => costToday == null || costAtSale == null ? null : costToday! - costAtSale!;
}

/// Today's USD per gram of 24 (from 21 when the source has no 24).
double? pureUsdOf(PricesState? p, Side side) {
  final g24 = p?.usdPerGram(24, side), g21 = p?.usdPerGram(21, side);
  return g24 ?? (g21 == null ? null : g21 * 24 / 21);
}

// ---------------------------------------------------------- القطع الراكدة

/// Whole days between two moments, by calendar day.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Pieces on display for [days] or more, oldest first.
List<({ShopPiece piece, int days})> stalePieces(Iterable<ShopPiece> onDisplay, DateTime now, int days) => [
  for (final p in onDisplay)
    if (p.createdAt != null && daysBetween(p.createdAt!, now) >= days) (piece: p, days: daysBetween(p.createdAt!, now)),
]..sort((a, b) => b.days.compareTo(a.days));

// -------------------------------------------------------- كبار العملاء

class CustomerWorth {
  CustomerWorth(this.customer);
  final Customer customer;
  int count = 0;
  double usd = 0, grams = 0;
  String last = '';
}

/// Customers by what they bought from [since] (`yyyy-mm-dd`, empty = always).
List<CustomerWorth> bestCustomers(Iterable<Customer> customers, Iterable<Sale> sales, {String since = ''}) {
  final by = {for (final c in customers) c.id: CustomerWorth(c)};
  for (final s in sales) {
    final w = by[s.customerId];
    if (w == null || !s.counts || s.date.compareTo(since) < 0) continue;
    w
      ..count += 1
      ..usd += s.receivedUsd
      ..grams += s.weight;
    if (s.date.compareTo(w.last) > 0) w.last = s.date;
  }
  return by.values.where((w) => w.count > 0).toList()..sort((a, b) => b.usd.compareTo(a.usd));
}
