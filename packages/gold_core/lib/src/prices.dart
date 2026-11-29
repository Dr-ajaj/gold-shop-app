/// Gold price model.
///
/// Gram prices in USD per karat (buy / sell) come from sp-today
/// («الليرة اليوم»); the USD→SYP rate comes from the Telegram channel
/// «الليرة الآن». The SYP value of a gram = USD gram price × dollar rate.
library;

const karats = [24, 22, 21, 18, 14];

enum Side { buy, sell }

class KaratPrice {
  const KaratPrice({required this.usdBuy, required this.usdSell});
  final double usdBuy;
  final double usdSell;
  double usd(Side s) => s == Side.buy ? usdBuy : usdSell;

  Map<String, double> toJson() => {'usdBuy': usdBuy, 'usdSell': usdSell};
  factory KaratPrice.fromJson(Map<String, Object?> j) => KaratPrice(
        usdBuy: (j['usdBuy'] as num).toDouble(),
        usdSell: (j['usdSell'] as num).toDouble(),
      );
}

/// Dollar rate in new SYP per 1 USD.
class FxRate {
  const FxRate({required this.buy, required this.sell});
  final double buy;
  final double sell;
  double pick(Side s) => s == Side.buy ? buy : sell;

  @override
  bool operator ==(Object other) => other is FxRate && other.buy == buy && other.sell == sell;
  @override
  int get hashCode => Object.hash(buy, sell);
  @override
  String toString() => 'FxRate(buy: $buy, sell: $sell)';
}

class GoldPrices {
  const GoldPrices({required this.byKarat, required this.usd});
  final Map<int, KaratPrice> byKarat;
  final FxRate usd;

  /// $ per gram used in calculations for [karat] on [side].
  double? usdPerGram(int karat, Side side) => byKarat[karat]?.usd(side);

  /// SYP (new) per gram = USD gram × dollar rate ([convSide] defaults to sell).
  double? sypPerGram(int karat, Side side, {Side convSide = Side.sell}) {
    final u = usdPerGram(karat, side);
    return u == null ? null : sypOfUsd(u, usd.pick(convSide));
  }
}

/// USD → new SYP at [rate].
double sypOfUsd(double usd, double rate) => usd * rate;
