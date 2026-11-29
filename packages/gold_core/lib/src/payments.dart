/// Payment lines of a sale (methods & currencies).
///
/// A sale is paid by one or more lines (cash / Sham Cash / bank card, in USD
/// or SYP) and optionally one "change given back" line that is subtracted.
/// SYP lines convert at the rate stored on the sale (new lira per USD).
library;

import 'format.dart';

enum PayMethod {
  cash('cash', 'كاش'),
  shamcash('shamcash', 'شام كاش'),
  card('card', 'بطاقة بنك'),

  /// Change given back to the customer: subtracted from the total.
  change('change', 'الباقي للزبون');

  const PayMethod(this.key, this.labelAr);
  final String key;
  final String labelAr;

  static PayMethod fromKey(String k) => switch (k) {
        'cash' => PayMethod.cash,
        'shamcash' || 'sham' => PayMethod.shamcash, // 'sham' = prototype key
        'card' => PayMethod.card,
        'change' => PayMethod.change,
        _ => throw ArgumentError.value(k, 'method'),
      };
}

enum Currency {
  usd('USD'),
  syp('SYP');

  const Currency(this.code);
  final String code;
  static Currency fromCode(String c) => c.toUpperCase() == 'SYP' ? Currency.syp : Currency.usd;
}

class PaymentLine {
  const PaymentLine({required this.method, required this.currency, required this.amount});

  final PayMethod method;
  final Currency currency;

  /// Always positive as entered; the sign comes from [method].
  final double amount;

  bool get isChange => method == PayMethod.change;

  /// Signed USD value at [rate] (new SYP per 1 USD).
  double usd(double rate) {
    final v = currency == Currency.syp ? amount / rate : amount;
    return isChange ? -v : v;
  }

  Map<String, Object> toJson() => {'m': method.key, 'cur': currency.code, 'amt': amount};

  factory PaymentLine.fromJson(Map<String, Object?> j) => PaymentLine(
        method: PayMethod.fromKey(j['m'] as String),
        currency: Currency.fromCode((j['cur'] as String?) ?? 'USD'),
        amount: (j['amt'] as num).toDouble(),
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

/// One line as text (port of `lineText`).
String paymentLineText(PaymentLine l, double rate, LiraMode mode) => l.currency == Currency.syp
    ? '${liraText(l.amount, mode)} ${l.method.labelAr} (≈ ${f2(l.amount / rate)} \$ على سعر ${fmtL(rate)})'
    : '${f2(l.amount)} \$ ${l.method.labelAr}';

/// All lines as text, optionally with "= total $" (port of `payText`).
String paymentsText(List<PaymentLine> lines, double rate, LiraMode mode, {bool withTotal = false}) {
  final b = StringBuffer();
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    b.write(i > 0 ? (l.isChange ? ' − ' : ' + ') : (l.isChange ? '− ' : ''));
    b.write(paymentLineText(l, rate, mode));
  }
  return withTotal ? '$b = ${f2(receivedUSD(lines, rate))} \$' : b.toString();
}

/// Validation result of an entered payment form (port of `readPay` rules).
String? validatePayments(List<PaymentLine> lines, double? rate) {
  if (lines.any((l) => !(l.amount.isFinite && l.amount > 0))) return 'مبلغ دفعة غير صحيح';
  if (lines.any((l) => l.currency == Currency.syp) && !(rate != null && rate > 0)) {
    return 'أدخل سعر السوق للّيرة';
  }
  if (!lines.any((l) => !l.isChange)) return 'أدخل المبلغ المستلم';
  return null;
}
