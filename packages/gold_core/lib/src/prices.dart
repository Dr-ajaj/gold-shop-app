/// Gold price model.
///
/// Gram prices in USD per karat (buy / sell) come from sp-today
/// («الليرة اليوم»); the USD→SYP rate comes from the Telegram channel
/// «الليرة الآن». The SYP value of a gram = USD gram price × dollar rate,
/// unless the official lira gram from the Syrian Precious Metals Authority
/// (karats 24/21/18, [KaratPrice.sypBuy]/[KaratPrice.sypSell]) is known:
/// then that is shown as is (decision 2026-12-17).
library;

const karats = [24, 22, 21, 18, 14];

/// [karats], then those of [others] that are not among them (a karat the hub
/// added to a shop, v204), highest first.
List<int> karatsWith(Iterable<int> others) => [...karats, ...{...others}.difference({...karats}).toList()..sort((a, b) => b - a)];

/// The gram price of [karat] in [byKarat]. A karat outside [karats] has no
/// price of its own in any source: it is the 24-karat gram × karat ÷ 24.
KaratPrice? karatPriceOf(Map<int, KaratPrice> byKarat, int karat) {
  final own = byKarat[karat], p24 = byKarat[24];
  if (own != null || p24 == null || karats.contains(karat)) return own;
  double part(double v) => v * karat / 24;
  return KaratPrice(
    usdBuy: part(p24.usdBuy),
    usdSell: part(p24.usdSell),
    sypBuy: p24.sypBuy == null ? null : part(p24.sypBuy!),
    sypSell: p24.sypSell == null ? null : part(p24.sypSell!),
  );
}

enum Side { buy, sell }

class KaratPrice {
  const KaratPrice({required this.usdBuy, required this.usdSell, this.sypBuy, this.sypSell});
  final double usdBuy;
  final double usdSell;

  /// Official lira gram (new SYP) from the authority; null = not published
  /// for this karat / switch off / hand-typed price → USD × rate.
  final double? sypBuy;
  final double? sypSell;
  double usd(Side s) => s == Side.buy ? usdBuy : usdSell;
  double? syp(Side s) => s == Side.buy ? sypBuy : sypSell;

  Map<String, double> toJson() => {
        'usdBuy': usdBuy,
        'usdSell': usdSell,
        if (sypBuy != null) 'sypBuy': sypBuy!,
        if (sypSell != null) 'sypSell': sypSell!,
      };
  factory KaratPrice.fromJson(Map<String, Object?> j) => KaratPrice(
        usdBuy: (j['usdBuy'] as num).toDouble(),
        usdSell: (j['usdSell'] as num).toDouble(),
        sypBuy: (j['sypBuy'] as num?)?.toDouble(),
        sypSell: (j['sypSell'] as num?)?.toDouble(),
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
  double? usdPerGram(int karat, Side side) => karatPriceOf(byKarat, karat)?.usd(side);

  /// SYP (new) per gram: the authority's official gram when known, else
  /// USD gram × dollar rate ([convSide] defaults to sell).
  double? sypPerGram(int karat, Side side, {Side convSide = Side.sell}) {
    final o = karatPriceOf(byKarat, karat)?.syp(side);
    if (o != null) return o;
    final u = usdPerGram(karat, side);
    return u == null ? null : sypOfUsd(u, usd.pick(convSide));
  }
}

/// USD → new SYP at [rate].
double sypOfUsd(double usd, double rate) => usd * rate;
