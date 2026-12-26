/// تبديل: valuing the customer's old gold against a new piece from stock.
library;

import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';

/// USD per gram for [karat] on [side]; a karat missing from the screen is
/// converted from 24K by purity (karat / 24).
double? gramPrice(PricesState? ps, int karat, Side side) {
  final direct = ps?.usdPerGram(karat, side);
  if (direct != null && direct > 0) return direct;
  final p24 = ps?.usdPerGram(24, side);
  return p24 == null || p24 <= 0 ? null : p24 * karat / 24;
}

class ExchangeCalc {
  const ExchangeCalc({
    required this.matchedGrams,
    required this.excessGrams,
    required this.matchedValue,
    required this.excessValue,
    required this.newPrice,
  });

  /// Old grams valued at the screen buy price (up to the new piece weight).
  final double matchedGrams;

  /// Old grams above the new piece weight (valued at the typed lower price).
  final double excessGrams;
  final double matchedValue;
  final double excessValue;

  /// Price of the new piece (USD).
  final double newPrice;

  bool get hasExcess => excessGrams > 0;
  double get oldValue => matchedValue + excessValue;

  /// > 0: the customer pays; < 0: the shop refunds.
  double get difference => newPrice - oldValue;
}

/// Rules: new weight ≥ old weight → all old grams at [screenBuy]. Old weight >
/// new weight → [newWeight] grams at [screenBuy], the excess at [excessPerGram].
ExchangeCalc exchangeCalc({
  required double oldWeight,
  required double screenBuy,
  required double newWeight,
  required double newPrice,
  double excessPerGram = 0,
}) {
  final matched = oldWeight > newWeight ? newWeight : oldWeight;
  final excess = oldWeight > newWeight ? oldWeight - newWeight : 0.0;
  final ex = excessPerGram.isFinite && excessPerGram > 0 ? excessPerGram : 0.0;
  return ExchangeCalc(
    matchedGrams: matched,
    excessGrams: excess,
    matchedValue: matched * screenBuy,
    excessValue: excess * ex,
    newPrice: newPrice,
  );
}

/// The two records of one exchange: the new piece leaves stock as a [Sale],
/// the old gold comes in as a [Purchase]; both share [exchangeId].
///
/// Only the cash difference goes through the drawer: a cash line when the
/// customer pays, a «الباقي للزبون» line when the shop refunds.
({Sale sale, Purchase purchase}) buildExchange({
  required String date,
  required int oldKarat,
  required double oldWeight,
  required int newKarat,
  required double newWeight,
  required double newBasePerGram,
  required ExchangeCalc calc,
  String? customerId,
  String note = '',
}) {
  final id = newId();
  final d = calc.difference;
  final line = d >= 0
      ? LocalCur.cashLine(d)
      : LocalCur.cashLine(-d, method: PayMethod.change);
  final label = note.trim().isEmpty ? tx('تبديل', 'استبدال') : tx('تبديل: ${note.trim()}', tr('استبدال: {0}', [note.trim()]));
  final sale = Sale(
    id: newId(),
    date: date,
    karat: newKarat,
    price: newBasePerGram,
    weight: newWeight,
    receivedUsd: calc.newPrice,
    note: label,
    customerId: customerId,
    payments: [line],
    exchangeId: id,
  );
  final purchase = Purchase.create(
    date: date,
    karat: oldKarat,
    price: oldWeight > 0 ? calc.oldValue / oldWeight : 0,
    weight: oldWeight,
    total: calc.oldValue,
    // Stored text: real digits even while the screen hides numbers.
    note: NumMask.raw(() => tx('$label · ذهب قديم مقابل ${fw(newWeight)} غ عيار $newKarat', tr('{0} · ذهب قديم مقابل {1} جم عيار {2}', [label, fw(newWeight), newKarat]))),
    customerId: customerId,
    exchangeId: id,
  );
  return (sale: sale, purchase: purchase);
}
