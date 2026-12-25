import 'package:flutter/foundation.dart';
import 'package:gold_core/gold_core.dart';

import 'common.dart';

/// How money left the drawer for a purchase or an expense (v167). The amount
/// itself stays the record's own total in USD; this says which drawer it came
/// out of. A record without it was cash.
@immutable
class PaidBy {
  const PaidBy(this.method, this.currency, [this.rate]);
  final PayMethod method;
  final Currency currency;

  /// Units of [currency] per 1 USD that day (null for USD).
  final double? rate;

  /// [usd] in [currency].
  double amount(double usd) => currency == Currency.usd ? usd : usd * (rate ?? double.nan);

  static Map<String, Object?> toRow(PaidBy? p) => {'pay_method': p?.method.key, 'pay_currency': p?.currency.code, 'pay_rate': p?.rate};

  static PaidBy? fromRow(Map<String, Object?> r) {
    final m = r['pay_method'] as String?;
    if (m == null) return null;
    return PaidBy(PayMethod.fromKey(m), Currency.fromCode((r['pay_currency'] as String?) ?? 'USD'), numOrNull(r['pay_rate']));
  }

  /// [row] for a server that does not have these columns yet.
  static Map<String, Object?>? rowForOldServer(Map<String, Object?> row) =>
      row.containsKey('pay_method') ? ({...row}..removeWhere((k, _) => k.startsWith('pay_'))) : null;

  @override
  bool operator ==(Object other) => other is PaidBy && other.method == method && other.currency == currency && other.rate == rate;
  @override
  int get hashCode => Object.hash(method, currency, rate);
}
