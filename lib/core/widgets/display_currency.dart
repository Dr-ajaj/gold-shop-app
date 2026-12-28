/// «عملة العرض»: amounts are saved and calculated in USD exactly as before;
/// only what is shown is converted to the shop's chosen currency.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

/// Current display currency (set by [DisplayCurrencyScope]).
abstract final class DispCur {
  static DisplayCurrency cur = DisplayCurrency.usd;

  /// Units per 1 USD.
  static double rate = 1;

  static String get sym => cur.symbol;

  /// Number only (no symbol), converted: for tiles whose label carries [sym].
  static String amt(num? usd) {
    if (NumMask.on) return NumMask.text;
    final v = (usd ?? 0).toDouble();
    if (cur == DisplayCurrency.usd || !(rate > 0)) return f2(v);
    final x = v * rate;
    return cur == DisplayCurrency.syp ? fmtL(x) : f2(x);
  }

  /// [usd] shown in the display currency, e.g. `1835.00 $` or `6,881.25 ر.س`.
  static String money(num? usd) {
    if (NumMask.on) return Terms.english ? '$sym ${NumMask.text}' : '${NumMask.text} $sym';
    final v = (usd ?? 0).toDouble();
    if (cur == DisplayCurrency.usd || !(rate > 0)) return '${f2(v)} \$';
    final x = v * rate;
    final n = cur == DisplayCurrency.syp ? fmtL(x) : f2(x);
    return Terms.english ? '$sym $n' : '$n $sym';
  }
}

/// The Saudi market of the Saudi base app («حساب العرض» included): the whole
/// app works in the display currency, typed amounts included. Saved values and
/// the calculation stay in USD; amounts are converted where they are typed and
/// where they are shown.
///
/// [on] is false in Dar Dahab and in the Syrian market (REFERENCE §74), and
/// every helper then answers exactly what Dar Dahab shows (dollars typed, the
/// lira beside them).
abstract final class LocalCur {
  /// Set by [DisplayCurrencyScope]: the Saudi base app in the Saudi market.
  static bool showcase = false;

  static bool get on => showcase && DispCur.cur != DisplayCurrency.usd && DispCur.rate > 0;

  /// Saudi payment methods and currencies (the showcase, unless it is set to
  /// the Syrian lira).
  static bool get saudi => showcase && DispCur.cur != DisplayCurrency.syp;

  static double get _rate => on ? DispCur.rate : 1;
  static String get sym => on ? DispCur.sym : r'$';
  static String get nameAr => on ? tr('ب{0}', [DispCur.cur.labelAr]) : tr('بالدولار');

  /// [usd] as a bare number with 2 or 4 decimals.
  static String n2(num? usd) => on ? DispCur.amt(usd) : f2(usd);
  static String n4(num? usd) => f4(usd == null ? null : usd * _rate);

  /// [usd] converted, as a number (exports).
  static double value(double usd) => usd * _rate;

  /// [usd] with its symbol.
  static String money(num? usd) => on ? DispCur.money(usd) : '${f2(usd)} \$';

  /// [usd] as the text of an input field.
  static String input(double usd) => on ? _js((usd * _rate * 100).round() / 100) : _js(usd);

  static String _js(double v) => v == v.truncateToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();

  /// Rate (0.75 \$ per gram, …) as input text, with up to 4 decimals.
  static String input4(double usd) => on ? _js((usd * _rate * 10000).round() / 10000) : _js(usd);

  /// USD value of a typed amount (NaN when it is not a number).
  static double parse(String text) => parseNum(text) / _rate;

  /// [text] rewritten in USD for the form logic, unchanged when not a number.
  static String usdText(String text) {
    if (!on) return text;
    final v = parse(text);
    return v.isFinite ? '$v' : text;
  }

  /// Riyals per dollar (official peg).
  static double get sarPerUsd => DisplayCurrency.sar.defaultRate;

  /// Dollars per euro: ECB reference rate of 2026-12-21. Only fills the rate
  /// field, which the shop can change on every payment.
  static const _usdPerEur = 1.0707;
  static double get sarPerEur => (sarPerUsd * _usdPerEur * 1000).round() / 1000;

  /// Currency of a new payment line.
  static Currency get payCurrency => saudi ? Currency.sar : Currency.usd;

  /// A cash (or change) line worth [usd], in [payCurrency].
  static PaymentLine cashLine(double usd, {PayMethod method = PayMethod.cash}) => saudi
      ? PaymentLine(method: method, currency: Currency.sar, amount: (usd * sarPerUsd * 100).round() / 100, perUsd: sarPerUsd)
      : PaymentLine(method: method, currency: Currency.usd, amount: usd);
}

/// The market the app works in (REFERENCE §74), from the chosen currency: on
/// the Saudi base the new Syrian pound is the Syrian market (everything as in
/// Dar Dahab) and any other currency the Saudi one. Dar Dahab is always
/// Syria, and its «حساب العرض» always the Saudi sample, as before.
final marketProvider = Provider<Market>((ref) {
  final saudiApp = ref.watch(saudiModeProvider);
  if (!HomeShop.saudi) return saudiApp ? Market.saudi : Market.syria;
  final s = ref.watch(shopSettingsProvider).value ?? const ShopSettings();
  return AppMarket.of(saudiApp: true, syrianPound: s.displayCurrency == DisplayCurrency.syp);
});

/// Provider of (currency, rate) from the shop settings and today's dollar.
final displayCurrencyProvider = Provider<(DisplayCurrency, double)>((ref) {
  final s = ref.watch(shopSettingsProvider).value ?? const ShopSettings();
  final c = s.displayCurrency;
  if (c == DisplayCurrency.syp) {
    final fx = ref.watch(pricesStateProvider.select((p) => p.value?.fx));
    return (c, fx?.sell ?? 0);
  }
  return (c, s.currencyRate(c));
});

class DisplayCurrencyScope extends ConsumerStatefulWidget {
  const DisplayCurrencyScope({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<DisplayCurrencyScope> createState() => _DisplayCurrencyScopeState();
}

class _DisplayCurrencyScopeState extends ConsumerState<DisplayCurrencyScope> {
  @override
  void dispose() {
    DispCur.cur = DisplayCurrency.usd;
    DispCur.rate = 1;
    LocalCur.showcase = false;
    AppMarket.current = Market.syria;
    super.dispose();
  }

  void _rebuildAll() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    final (c, r) = ref.watch(displayCurrencyProvider);
    final saudiApp = ref.watch(saudiModeProvider);
    final market = ref.watch(marketProvider);
    final showcase = saudiApp && market == Market.saudi;
    final moved = AppMarket.current != market;
    // The words follow the market on the Saudi base; «حساب العرض» of Dar
    // Dahab keeps the ones it opened with.
    final words = HomeShop.saudi ? market == Market.saudi : Terms.saudi;
    if (DispCur.cur != c || DispCur.rate != r || LocalCur.showcase != showcase || moved || Terms.saudi != words) {
      // One switch: the market moves the prices, units, payments and words.
      AppMarket.current = market;
      Terms.saudi = words;
      LocalCur.showcase = showcase;
      DispCur.cur = c;
      DispCur.rate = r;
      _rebuildAll();
      if (moved) {
        final prices = ref.read(pricesServiceProvider);
        scheduleMicrotask(prices.marketChanged);
      }
    }
    return widget.child;
  }
}
