/// «عملة العرض»: amounts are saved and calculated in USD exactly as before;
/// only what is shown is converted to the shop's chosen currency.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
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
    if (NumMask.on) return '${NumMask.text} $sym';
    final v = (usd ?? 0).toDouble();
    if (cur == DisplayCurrency.usd || !(rate > 0)) return '${f2(v)} \$';
    final x = v * rate;
    return cur == DisplayCurrency.syp ? '${fmtL(x)} $sym' : '${f2(x)} $sym';
  }
}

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
    if (DispCur.cur != c || DispCur.rate != r) {
      DispCur.cur = c;
      DispCur.rate = r;
      _rebuildAll();
    }
    return widget.child;
  }
}
