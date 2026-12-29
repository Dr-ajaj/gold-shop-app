import 'package:gold_core/gold_core.dart';

import 'common.dart';
import 'home_shop.dart';
import 'tools.dart';

/// Where live prices come from first; the other one is the fallback.
enum PricesSourcePref {
  site('site', 'الموقع'),
  telegram('telegram', 'تيليغرام');

  const PricesSourcePref(this.key, this._labelAr);
  final String key;
  final String _labelAr;
  String get labelAr => tr(_labelAr);
  static PricesSourcePref fromKey(Object? k) => k == 'telegram' ? PricesSourcePref.telegram : PricesSourcePref.site;
}

/// Shop-wide settings (table `shop_settings`, one row per key).
class ShopSettings {
  const ShopSettings({
    this.convSide = Side.sell,
    this.pricePick = Side.sell,
    this.selKarat = 21,
    this.autoRefresh = true,
    this.refreshMinutes = 30,
    this.expenseCategories = const ['إيجار', 'كهرباء', 'رواتب', 'أخرى'],
    this.manualGold,
    this.manualFx,
    this.extra = const {},
  });

  /// SYP is shown in the new lira only (user, 2026-12-21). Any older stored
  /// `lira_mode` (old / both) is ignored; amounts were always kept in new lira.
  LiraMode get liraMode => LiraMode.newLira;

  /// FX side used to turn USD grams into SYP (default مبيع).
  final Side convSide;

  /// Which gold side pre-fills a new sale's price (default مبيع).
  final Side pricePick;

  /// Karat pre-selected in forms.
  final int selKarat;

  /// Fetch prices automatically on open / every [refreshMinutes].
  final bool autoRefresh;
  final int refreshMinutes;
  final List<String> expenseCategories;

  /// Manual override, when set (wins over fetched values).
  final Map<int, KaratPrice>? manualGold;
  final FxRate? manualFx;

  /// Any other key (forward compatible).
  final Map<String, Object?> extra;

  /// Prices source (stored as `price_source`; default الموقع).
  PricesSourcePref get pricesSource => PricesSourcePref.fromKey(extra['price_source']);
  ShopSettings withPricesSource(PricesSourcePref p) => copyWith(extra: {...extra, 'price_source': p.key});

  ShopSettings copyWith({
    Side? convSide,
    Side? pricePick,
    int? selKarat,
    bool? autoRefresh,
    int? refreshMinutes,
    List<String>? expenseCategories,
    Map<int, KaratPrice>? Function()? manualGold,
    FxRate? Function()? manualFx,
    Map<String, Object?>? extra,
  }) => ShopSettings(
    convSide: convSide ?? this.convSide,
    pricePick: pricePick ?? this.pricePick,
    selKarat: selKarat ?? this.selKarat,
    autoRefresh: autoRefresh ?? this.autoRefresh,
    refreshMinutes: refreshMinutes ?? this.refreshMinutes,
    expenseCategories: expenseCategories ?? this.expenseCategories,
    manualGold: manualGold != null ? manualGold() : this.manualGold,
    manualFx: manualFx != null ? manualFx() : this.manualFx,
    extra: extra ?? this.extra,
  );

  /// key → jsonb value, as stored.
  Map<String, Object?> toKv() => {
    ...extra,
    'lira_mode': 'new', // still read by older app versions and the TV screen
    'conv_side': convSide.name,
    'price_pick': pricePick.name,
    'sel_karat': selKarat,
    'auto_refresh': autoRefresh,
    'refresh_minutes': refreshMinutes,
    'expense_categories': expenseCategories,
    'manual_gold': manualGold == null
        ? null
        : {for (final e in manualGold!.entries) '${e.key}': {'usd_buy': e.value.usdBuy, 'usd_sell': e.value.usdSell}},
    'manual_fx': manualFx == null ? null : {'buy': manualFx!.buy, 'sell': manualFx!.sell},
  };

  static const _known = {
    'lira_mode', 'conv_side', 'price_pick', 'sel_karat', 'auto_refresh', 'refresh_minutes', //
    'expense_categories', 'manual_gold', 'manual_fx',
  };

  factory ShopSettings.fromKv(Map<String, Object?> kv) {
    Side side(Object? v) => v == 'buy' ? Side.buy : Side.sell;
    Map<int, KaratPrice>? gold;
    if (kv['manual_gold'] is Map) {
      gold = {};
      for (final e in (kv['manual_gold'] as Map).entries) {
        final v = (e.value as Map).cast<String, Object?>();
        final k = int.tryParse('${e.key}');
        if (k != null) gold[k] = KaratPrice(usdBuy: numOr0(v['usd_buy']), usdSell: numOr0(v['usd_sell']));
      }
    }
    final fx = kv['manual_fx'] is Map ? (kv['manual_fx'] as Map).cast<String, Object?>() : null;
    return ShopSettings(
      convSide: side(kv['conv_side']),
      pricePick: side(kv['price_pick']),
      selKarat: (numOrNull(kv['sel_karat']) ?? 21).toInt(),
      autoRefresh: kv['auto_refresh'] != false,
      refreshMinutes: (numOrNull(kv['refresh_minutes']) ?? 30).toInt(),
      expenseCategories: (kv['expense_categories'] as List?)?.map((e) => '$e').toList() ??
          ['إيجار', 'كهرباء', 'رواتب', 'أخرى'],
      manualGold: gold,
      manualFx: fx == null ? null : FxRate(buy: numOr0(fx['buy']), sell: numOr0(fx['sell'])),
      extra: {for (final e in kv.entries) if (!_known.contains(e.key)) e.key: e.value},
    );
  }
}

/// «تنبيه حركة السعر» limits, kept with the shop settings (`price_alerts`).
extension PriceAlertsX on ShopSettings {
  Map<int, PriceAlert> get priceAlerts {
    final raw = extra['price_alerts'];
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (int.tryParse('${e.key}') != null && !PriceAlert.fromJson(e.value).isEmpty) int.parse('${e.key}'): PriceAlert.fromJson(e.value),
    };
  }

  ShopSettings withPriceAlerts(Map<int, PriceAlert> a) => copyWith(extra: {
    ...extra,
    'price_alerts': {for (final e in a.entries) if (!e.value.isEmpty) '${e.key}': e.value.toJson()},
  });
}

/// «ثيم شاشة الأسعار» (`screen_theme`, read by the TV screen via screen_prices).
extension ScreenThemeX on ShopSettings {
  String? get screenTheme => extra['screen_theme'] is String ? extra['screen_theme'] as String : null;
  ShopSettings withScreenTheme(String id) => copyWith(extra: {...extra, 'screen_theme': id});
}

/// «إظهار السعر التقريبي بالدولار» (Saudi base, Syrian pound): the small
/// «≈ 95.00 \$» line under each lira gram price on «أسعار اليوم». Stored as
/// `usd_hint`; on unless switched off.
extension UsdHintX on ShopSettings {
  bool get showUsdHint => extra['usd_hint'] != false;
  ShopSettings withUsdHint(bool on) => copyWith(extra: {...extra, 'usd_hint': on});
}

/// Where the lira gram price of a Syrian shop on the Saudi base comes from
/// («الأسعار ومصادرها», owner 2026-12-30): the metals authority (default)
/// or الليرة اليوم (USD gram × the dollar rate). The one not picked is the
/// automatic backup. Stored as `gold_source`.
enum GoldSourcePref {
  pma('pma'),
  spToday('sp_today');

  const GoldSourcePref(this.key);
  final String key;
  static GoldSourcePref fromKey(Object? k) => k == 'sp_today' ? GoldSourcePref.spToday : GoldSourcePref.pma;
}

extension GoldSourceX on ShopSettings {
  GoldSourcePref get goldSource => GoldSourcePref.fromKey(extra['gold_source']);
  ShopSettings withGoldSource(GoldSourcePref g) => copyWith(extra: {...extra, 'gold_source': g.key});
}

/// Interface currency (display only: amounts are stored and calculated in USD
/// exactly as before). Stored as `display_currency`; default USD = today's look.
enum DisplayCurrency {
  usd('USD', 'دولار أمريكي', r'$', 1),
  syp('SYP', 'ليرة سورية', 'ل.س', 0),
  sar('SAR', 'ريال سعودي', 'ر.س', 3.75),
  kwd('KWD', 'دينار كويتي', 'د.ك', 0.307),
  qar('QAR', 'ريال قطري', 'ر.ق', 3.64),
  aed('AED', 'درهم إماراتي', 'د.إ', 3.6725),
  bhd('BHD', 'دينار بحريني', 'د.ب', 0.376),
  omr('OMR', 'ريال عماني', 'ر.ع', 0.3845),
  jod('JOD', 'دينار أردني', 'د.أ', 0.709);

  /// Fixed (pegged) to the dollar by its central bank; others float and the shop can edit the rate.
  bool get pegged => this != syp && this != kwd;

  const DisplayCurrency(this.code, this._labelAr, this._symbol, this.defaultRate);
  final String code;
  final String _labelAr;
  String get labelAr => tr(_labelAr);
  final String _symbol;

  /// «ر.س», or the currency's code in English.
  String get symbol => Terms.english && this != usd ? code : _symbol;

  /// Units per 1 USD (SYP uses the app's own day rate, so 0 here).
  final double defaultRate;

  static DisplayCurrency fromCode(Object? c) =>
      DisplayCurrency.values.firstWhere((e) => e.code == c, orElse: () => DisplayCurrency.usd);
}

/// Currencies to choose from, the Syrian pound included: on the Saudi base it
/// switches the app to the Syrian market (REFERENCE §74), whose prices bring
/// its rate.
List<DisplayCurrency> get shownCurrencies => DisplayCurrency.values;

extension DisplayCurrencyX on ShopSettings {
  /// Never chosen: on the Saudi base the currency of the shop's country (the
  /// new Syrian pound for a Syrian shop, riyals for a Saudi one), dollars
  /// elsewhere. The last one chosen is kept in the settings.
  DisplayCurrency get displayCurrency => extra['display_currency'] == null && HomeShop.saudi
      ? (HomeShop.saudiByDefault ? DisplayCurrency.sar : DisplayCurrency.syp)
      : DisplayCurrency.fromCode(extra['display_currency']);
  ShopSettings withDisplayCurrency(DisplayCurrency c) => copyWith(extra: {...extra, 'display_currency': c.code});

  /// Units per 1 USD for [c]: the shop's own value (`currency_rates`) or the default.
  double currencyRate(DisplayCurrency c) {
    final m = extra['currency_rates'];
    final v = m is Map ? numOrNull(m[c.code]) : null;
    return (v != null && v > 0) ? v.toDouble() : c.defaultRate;
  }

  ShopSettings withCurrencyRate(DisplayCurrency c, double rate) {
    final m = extra['currency_rates'];
    return copyWith(extra: {...extra, 'currency_rates': {if (m is Map) ...m.cast<String, Object?>(), c.code: rate}});
  }
}
