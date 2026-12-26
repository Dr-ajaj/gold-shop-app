/// Payment lines of a sale (methods & currencies).
///
/// A sale is paid by one or more lines (cash / Sham Cash / bank card, in USD
/// or SYP) and optionally one "change given back" line that is subtracted.
/// SYP lines convert at the rate stored on the sale (new lira per USD).
library;

import 'format.dart';
import 'terms.dart';

enum PayMethod {
  cash('cash', 'كاش'),
  shamcash('shamcash', 'شام كاش'),
  card('card', 'بطاقة بنك'),

  // Saudi shops.
  mada('mada', 'مدى'),
  visa('visa', 'فيزا'),
  mastercard('mastercard', 'ماستركارد'),
  amex('amex', 'أمريكان إكسبريس'),
  tamara('tamara', 'تمارا'),
  tabby('tabby', 'تابي'),

  /// Change given back to the customer: subtracted from the total.
  change('change', 'الباقي للزبون');

  const PayMethod(this.key, this._labelAr);
  final String key;
  final String _labelAr;
  String get labelAr => tr(_labelAr);

  static PayMethod fromKey(String k) => switch (k) {
        'cash' => PayMethod.cash,
        'shamcash' || 'sham' => PayMethod.shamcash, // 'sham' = prototype key
        'card' => PayMethod.card,
        'mada' => PayMethod.mada,
        'visa' => PayMethod.visa,
        'mastercard' => PayMethod.mastercard,
        'amex' => PayMethod.amex,
        'tamara' => PayMethod.tamara,
        'tabby' => PayMethod.tabby,
        'change' => PayMethod.change,
        _ => throw ArgumentError.value(k, 'method'),
      };
}

enum Currency {
  usd('USD'),
  syp('SYP'),
  sar('SAR'),
  eur('EUR');

  const Currency(this.code);
  final String code;

  /// Currencies whose [PaymentLine] keeps its own rate ([PaymentLine.perUsd]).
  bool get ownRate => this == sar || this == eur;

  static Currency fromCode(String c) => switch (c.toUpperCase()) {
        'SYP' => Currency.syp,
        'SAR' => Currency.sar,
        'EUR' => Currency.eur,
        _ => Currency.usd,
      };
}

class PaymentLine {
  const PaymentLine({required this.method, required this.currency, required this.amount, this.perUsd});

  final PayMethod method;
  final Currency currency;

  /// Always positive as entered; the sign comes from [method].
  final double amount;

  /// Units of [currency] per 1 USD when the line was entered ([Currency.ownRate]
  /// currencies only; null for USD and SYP).
  final double? perUsd;

  /// Same line with another [amount].
  PaymentLine withAmount(double amount) => PaymentLine(method: method, currency: currency, amount: amount, perUsd: perUsd);

  bool get isChange => method == PayMethod.change;

  /// Signed USD value at [rate] (new SYP per 1 USD).
  double usd(double rate) {
    final v = switch (currency) {
      Currency.usd => amount,
      Currency.syp => amount / rate,
      Currency.sar || Currency.eur => amount / (perUsd ?? double.nan),
    };
    return isChange ? -v : v;
  }

  Map<String, Object> toJson() => {'m': method.key, 'cur': currency.code, 'amt': amount, if (perUsd != null) 'per_usd': perUsd!};

  factory PaymentLine.fromJson(Map<String, Object?> j) => PaymentLine(
        method: PayMethod.fromKey(j['m'] as String),
        currency: Currency.fromCode((j['cur'] as String?) ?? 'USD'),
        amount: (j['amt'] as num).toDouble(),
        perUsd: (j['per_usd'] as num?)?.toDouble(),
      );
}

/// Total received in USD (port of `paySum`).
double receivedUSD(Iterable<PaymentLine> lines, double rate) =>
    lines.fold(0.0, (a, l) => a + l.usd(rate));

/// Lines of a stored sale; legacy sales without lines are one USD cash line.
List<PaymentLine> salePayments(List<PaymentLine>? lines, double received) =>
    (lines != null && lines.isNotEmpty)
        ? lines
        : [PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: received)];

/// One line as text (port of `lineText`). [money] writes a USD value in the
/// shop's own currency (default: dollars).
String paymentLineText(PaymentLine l, double rate, LiraMode mode, {String Function(double usd)? money}) {
  String approx(double usd) => money == null ? '${f2(usd)} \$' : money(usd);
  return switch (l.currency) {
    Currency.syp => tr('{0} {1} (≈ {2} على سعر {3})', [liraText(l.amount, mode), l.method.labelAr, approx(l.amount / rate), fmtL(rate)]),
    Currency.usd => '${f2(l.amount)} \$ ${l.method.labelAr}',
    Currency.sar => tr('{0} ر.س {1}', [f2(l.amount), l.method.labelAr]),
    Currency.eur => '${f2(l.amount)} € ${l.method.labelAr} (≈ ${approx(l.amount / (l.perUsd ?? double.nan))})',
  };
}

/// All lines as text, optionally with "= total $" (port of `payText`).
String paymentsText(List<PaymentLine> lines, double rate, LiraMode mode, {bool withTotal = false, String Function(double usd)? money}) {
  final b = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    b.write(i > 0 ? (l.isChange ? ' − ' : ' + ') : (l.isChange ? '− ' : ''));
    b.write(paymentLineText(l, rate, mode, money: money));
  }
  if (!withTotal) return b.toString();
  final sum = receivedUSD(lines, rate);
  return '$b = ${money == null ? '${f2(sum)} \$' : money(sum)}';
}

/// Validation result of an entered payment form (port of `readPay` rules).
String? validatePayments(List<PaymentLine> lines, double? rate) {
  if (lines.any((l) => !(l.amount.isFinite && l.amount > 0))) return tr('مبلغ دفعة غير صحيح');
  if (lines.any((l) => l.currency == Currency.syp) && !(rate != null && rate > 0)) {
    return tr('أدخل سعر السوق للّيرة');
  }
  if (!lines.any((l) => !l.isChange)) return tr('أدخل المبلغ المستلم');
  return null;
}
