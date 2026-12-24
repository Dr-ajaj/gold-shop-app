/// World gold price (spot, USD per troy ounce) as gram prices per karat:
/// the source of shops outside Syria.
///
/// The answer is JSON from [WorldGoldParser.url]. Buy and sell are both the
/// spot price of the pure gold in the karat; a shop that wants its own margin
/// types its prices by hand.
library;

import 'dart:convert';

import '../prices.dart';
import 'sp_today.dart';

class WorldGoldParser {
  const WorldGoldParser();

  static final url = Uri.parse('https://xaus.com/api/v1/spot');

  /// Grams in a troy ounce.
  static const gramsPerOunce = 31.1034768;

  /// Anything outside is a broken answer, not a price.
  static const _minOunce = 500.0, _maxOunce = 50000.0;

  /// USD per gram of [karat] at [ounce] USD per troy ounce of pure gold.
  static double gramUsd(double ounce, int karat) =>
      (ounce / gramsPerOunce * karat / 24 * 10000).round() / 10000;

  GoldParse parse(String body) {
    Object? j;
    try {
      j = jsonDecode(body);
    } on FormatException {
      return const GoldFormatError('not json');
    }
    final v = j is Map ? j['spot_usd_oz'] : null;
    final ounce = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    if (ounce == null || !(ounce >= _minOunce && ounce <= _maxOunce)) {
      return GoldFormatError('spot_usd_oz: $v');
    }
    return GoldOk({
      for (final k in karats)
        k: KaratPrice(usdBuy: gramUsd(ounce, k), usdSell: gramUsd(ounce, k)),
    });
  }
}
