import 'package:gold_core/gold_core.dart';

import 'common.dart';

enum PriceSourceKind {
  spToday('sp_today'),
  telegram('telegram'),
  world('world'),
  manual('manual');

  const PriceSourceKind(this.key);
  final String key;
  static PriceSourceKind fromKey(String k) =>
      PriceSourceKind.values.firstWhere((s) => s.key == k, orElse: () => PriceSourceKind.manual);
}

/// A stored set of prices (table `price_snapshots`).
class PriceSnapshot {
  const PriceSnapshot({required this.id, required this.takenAt, required this.source, this.gold = const {}, this.fx});

  final String id;
  final DateTime takenAt;
  final PriceSourceKind source;

  /// Karat → USD buy/sell per gram (empty for an FX-only snapshot).
  final Map<int, KaratPrice> gold;

  /// SYP (new) per USD (null for a gold-only snapshot).
  final FxRate? fx;

  Map<String, Object?> toRow(String shopId) => {
    'id': id,
    'shop_id': shopId,
    'taken_at': takenAt.toUtc().toIso8601String(),
    'source': source.key,
    'gold': {
      for (final e in gold.entries)
        '${e.key}': {
          'usd_buy': e.value.usdBuy,
          'usd_sell': e.value.usdSell,
          if (e.value.sypBuy != null) 'syp_buy': e.value.sypBuy,
          if (e.value.sypSell != null) 'syp_sell': e.value.sypSell,
        },
    },
    'usd_buy': fx?.buy,
    'usd_sell': fx?.sell,
  };
  Map<String, Object?> toJson() => toRow('')..remove('shop_id');

  factory PriceSnapshot.fromRow(Map<String, Object?> r) {
    final g = <int, KaratPrice>{};
    for (final e in ((r['gold'] as Map?) ?? const {}).entries) {
      final k = int.tryParse('${e.key}');
      final v = (e.value as Map).cast<String, Object?>();
      if (k != null) {
        g[k] = KaratPrice(
          usdBuy: numOr0(v['usd_buy']),
          usdSell: numOr0(v['usd_sell']),
          sypBuy: numOrNull(v['syp_buy']),
          sypSell: numOrNull(v['syp_sell']),
        );
      }
    }
    final b = numOrNull(r['usd_buy']), s = numOrNull(r['usd_sell']);
    return PriceSnapshot(
      id: r['id'] as String,
      takenAt: dtOrNull(r['taken_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      source: PriceSourceKind.fromKey(r['source'] as String),
      gold: g,
      fx: (b != null && s != null) ? FxRate(buy: b, sell: s) : null,
    );
  }
  factory PriceSnapshot.fromJson(Map<String, Object?> j) => PriceSnapshot.fromRow(j);
}

/// Health of one price source.
enum SourceStatus {
  /// Never fetched yet in this session.
  idle,
  loading,
  ok,

  /// Network failed; the last snapshot is shown.
  offline,

  /// The page/post was reached but could not be parsed: «تغيّر شكل المصدر — حدّث التطبيق».
  formatChanged,
}

/// Everything the price card needs.
class PricesState {
  const PricesState({
    this.gold = const {},
    this.fx,
    this.goldUpdatedAt,
    this.fxUpdatedAt,
    this.goldStatus = SourceStatus.idle,
    this.fxStatus = SourceStatus.idle,
    this.manualGold = false,
    this.manualFx = false,
    this.convSide = Side.sell,
    this.fallbackNotice,
  });

  final Map<int, KaratPrice> gold;
  final FxRate? fx;
  final DateTime? goldUpdatedAt;
  final DateTime? fxUpdatedAt;
  final SourceStatus goldStatus;
  final SourceStatus fxStatus;

  /// True while a manual override is active for that part.
  final bool manualGold;
  final bool manualFx;

  /// Which FX side converts USD grams to SYP (setting; default مبيع).
  final Side convSide;

  /// Set when the chosen source failed and the other one answered
  /// (small notice, e.g. «تعذّر الموقع — الصرف من تيليغرام»).
  final String? fallbackNotice;

  static String get formatChangedMessage => tr('تغيّر شكل المصدر — حدّث التطبيق');

  bool get hasPrices => gold.isNotEmpty;
  bool get formatChanged => goldStatus == SourceStatus.formatChanged || fxStatus == SourceStatus.formatChanged;
  bool get loading => goldStatus == SourceStatus.loading || fxStatus == SourceStatus.loading;

  /// The core model, when both halves are known.
  GoldPrices? get prices => (gold.isNotEmpty && fx != null) ? GoldPrices(byKarat: gold, usd: fx!) : null;

  KaratPrice? gram(int karat) => karatPriceOf(gold, karat);

  double? usdPerGram(int karat, Side side) => gram(karat)?.usd(side);

  /// SYP gram = USD gram × FX ([convSide]).
  double? sypPerGram(int karat, Side side) => prices?.sypPerGram(karat, side, convSide: convSide);

  PricesState copyWith({
    Map<int, KaratPrice>? gold,
    FxRate? Function()? fx,
    DateTime? Function()? goldUpdatedAt,
    DateTime? Function()? fxUpdatedAt,
    SourceStatus? goldStatus,
    SourceStatus? fxStatus,
    bool? manualGold,
    bool? manualFx,
    Side? convSide,
    String? Function()? fallbackNotice,
  }) => PricesState(
    gold: gold ?? this.gold,
    fx: fx != null ? fx() : this.fx,
    goldUpdatedAt: goldUpdatedAt != null ? goldUpdatedAt() : this.goldUpdatedAt,
    fxUpdatedAt: fxUpdatedAt != null ? fxUpdatedAt() : this.fxUpdatedAt,
    goldStatus: goldStatus ?? this.goldStatus,
    fxStatus: fxStatus ?? this.fxStatus,
    manualGold: manualGold ?? this.manualGold,
    manualFx: manualFx ?? this.manualFx,
    convSide: convSide ?? this.convSide,
    fallbackNotice: fallbackNotice != null ? fallbackNotice() : this.fallbackNotice,
  );
}
