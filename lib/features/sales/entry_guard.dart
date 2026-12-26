/// «حارس الغلط»: a question before saving a price far from today's, or a
/// weight far above the usual. It only asks; no number or calculation changes.
library;

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'sales_providers.dart';
import 'widgets/ui.dart';

/// How far from today's price a typed price may be without a question.
const kPriceSlack = 0.10;

/// With little history, only a weight above this is questioned (grams).
const kNewShopWeight = 200.0;

/// One piece about to be saved. [price] is USD per gram.
typedef GuardPiece = ({int karat, double price, double weight});

/// The price of today [price] is too far from (below the lower side or above
/// the higher one); null when it looks right or there is nothing to compare.
double? farFromToday(double price, KaratPrice? today) {
  if (today == null || !(price > 0)) return null;
  final lo = min(today.usdBuy, today.usdSell), hi = max(today.usdBuy, today.usdSell);
  if (!(lo > 0)) return null;
  if (price < lo * (1 - kPriceSlack)) return lo;
  if (price > hi * (1 + kPriceSlack)) return hi;
  return null;
}

/// The heaviest record of the last 90 days, and the weight above which a new
/// one is questioned: twice that (at least [kNewShopWeight] while the shop has
/// fewer than 20 records).
({double heaviest, double limit}) usualWeight(Iterable<(String, double)> history, String today) {
  final from = DateTime.parse(today).subtract(const Duration(days: 90)).toIso8601String().substring(0, 10);
  var n = 0;
  var heaviest = 0.0;
  for (final (date, weight) in history) {
    if (date.compareTo(from) < 0) continue;
    n++;
    heaviest = max(heaviest, weight);
  }
  return (heaviest: heaviest, limit: n < 20 ? max(kNewShopWeight, 2 * heaviest) : 2 * heaviest);
}

/// Every weight the shop saved, sales and purchases.
Iterable<(String, double)> salesWeights(WidgetRef ref) =>
    (ref.read(allSalesProvider).value ?? const <Sale>[]).where((s) => s.counts).map((s) => (s.date, s.weight));

Iterable<(String, double)> boughtWeights(WidgetRef ref) => [
  for (final p in ref.read(allPurchasesProvider).value ?? const <Purchase>[]) (p.date, p.weight),
  for (final s in ref.read(allScrapProvider).value ?? const <ScrapPurchase>[]) (s.date, s.weight),
  ...salesWeights(ref),
];

/// True = save. Asks once for everything that looks wrong in [pieces]; says
/// nothing when the hub closed the switch. Prices are compared only for
/// records dated today.
Future<bool> confirmEntry(
  BuildContext context,
  WidgetRef ref, {
  required String date,
  required List<GuardPiece> pieces,
  required Iterable<(String, double)> history,
}) async {
  if (!HomeShop.saudi || !ref.read(featureOpenProvider(Features.entryGuard))) return true;
  final today = ref.read(todayProvider);
  final gold = ref.read(pricesStateProvider).value?.gold ?? const <int, KaratPrice>{};
  final usual = usualWeight(history, today);
  final prices = <String>[], weights = <String>[];
  for (final p in pieces) {
    final ref_ = date == today ? farFromToday(p.price, gold[p.karat]) : null;
    if (ref_ != null) {
      final pct = ((p.price - ref_).abs() / ref_ * 100).round();
      prices.add(p.price < ref_
          ? tr('سعر الجرام {0} أقل من سعر اليوم لعيار {1} ({2}) بنسبة {3}٪.', [LocalCur.money(p.price), p.karat, LocalCur.money(ref_), pct])
          : tr('سعر الجرام {0} أعلى من سعر اليوم لعيار {1} ({2}) بنسبة {3}٪.', [LocalCur.money(p.price), p.karat, LocalCur.money(ref_), pct]));
    }
    if (p.weight > usual.limit) {
      weights.add(usual.heaviest > 0
          ? tr('الوزن {0} جم أكبر بكثير من المعتاد (أثقل قطعة خلال 3 أشهر: {1} جم).', [fw(p.weight), fw(usual.heaviest)])
          : tr('الوزن {0} جم أكبر من المعتاد.', [fw(p.weight)]));
    }
  }
  if (prices.isEmpty && weights.isEmpty) return true;
  return askConfirm(
    context,
    title: weights.isEmpty ? tr('تحقّق من السعر') : (prices.isEmpty ? tr('تحقّق من الوزن') : tr('تحقّق من الأرقام')),
    message: [...prices, ...weights, tr('هل تريد الحفظ؟')].join('\n'),
    okText: tr('حفظ'),
  );
}
