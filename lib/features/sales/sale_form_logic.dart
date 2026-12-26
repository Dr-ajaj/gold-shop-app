/// Pure logic of the «بيع جديد» form (port of readPay / liveForm / saveForm
/// checks of the prototype). No widgets here — every number comes from
/// gold_core so the form shows exactly what the owner's page shows.
library;

import 'package:gold_core/gold_core.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';

/// One editable payment row of the form.
class PayLineDraft {
  const PayLineDraft({this.method = PayMethod.cash, this.currency = Currency.usd, this.amountText = ''});

  final PayMethod method;
  final Currency currency;

  /// Raw text as typed (Arabic digits / `٫` accepted by [parseNum]).
  final String amountText;

  bool get isChange => method == PayMethod.change;

  PayLineDraft copyWith({PayMethod? method, Currency? currency, String? amountText}) => PayLineDraft(
    method: method ?? this.method,
    currency: currency ?? this.currency,
    amountText: amountText ?? this.amountText,
  );

  static PayLineDraft fromLine(PaymentLine l) =>
      PayLineDraft(method: l.method, currency: l.currency, amountText: _num(l.amount));

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
}

/// Result of reading the payment rows (port of `readPay`).
class PayRead {
  const PayRead({required this.lines, required this.rate, required this.error, required this.sum});

  /// Non-empty, valid lines in entry order.
  final List<PaymentLine> lines;

  /// Rate stored on the sale: the typed market rate, else the day's default.
  final double rate;

  /// Arabic error, or null when the payments are complete.
  final String? error;

  bool get ok => error == null;

  /// Total received in USD; NaN when not [ok]. Summed with the typed rate
  /// (or 1 when only USD lines exist), exactly like the page.
  final double sum;
}

/// [perUsd]: units per 1 USD of the currencies that keep their own rate (SAR, EUR).
PayRead readPayments(List<PayLineDraft> drafts, String rateText, double defaultRate, {Map<Currency, double> perUsd = const {}}) {
  final typedRate = parseNum(rateText);
  final lines = <PaymentLine>[];
  String? err;
  for (final d in drafts) {
    final raw = d.amountText.trim();
    if (raw.isEmpty) continue;
    final amt = parseNum(raw);
    if (!(amt.isFinite && amt > 0)) {
      err ??= tr('مبلغ دفعة غير صحيح');
      continue;
    }
    final own = d.currency.ownRate ? perUsd[d.currency] : null;
    if (d.currency.ownRate && !(own != null && own.isFinite && own > 0)) {
      err ??= d.currency == Currency.eur ? tr('أدخل سعر صرف اليورو') : tr('أدخل سعر صرف الريال');
      continue;
    }
    lines.add(PaymentLine(method: d.method, currency: d.currency, amount: amt, perUsd: own));
  }
  final rateOk = typedRate.isFinite && typedRate > 0;
  if (err == null && lines.any((l) => l.currency == Currency.syp) && !rateOk) err = tr('أدخل سعر السوق للّيرة');
  if (err == null && !lines.any((l) => !l.isChange)) err = tr('أدخل المبلغ المستلم');
  // The page sums with the typed rate (or 1 when only USD lines are present).
  final sumRate = rateOk ? typedRate : 1.0;
  final storedRate = rateOk ? typedRate : defaultRate;
  return PayRead(
    lines: lines,
    rate: storedRate,
    error: err,
    sum: err == null ? receivedUSD(lines, sumRate) : double.nan,
  );
}

/// Everything the live result box shows.
class SaleFormPreview {
  const SaleFormPreview({
    required this.weightReading,
    required this.receivedText,
    required this.feeNote,
    required this.calc,
    required this.pay,
    required this.paymentsText,
    required this.receivedSyp,
    required this.payError,
  });

  /// Arabic reading of the weight, '' when the weight is not valid.
  final String weightReading;

  /// Read-only «المبلغ المستلم $» field.
  final String receivedText;

  /// «= 0.3664 غ على القطعة (≈ 40.48 $)» or ''.
  final String feeNote;

  /// Null until price, weight and payments are all valid.
  final SaleCalc? calc;
  final PayRead pay;

  /// Payment breakdown with "= total $".
  final String paymentsText;

  /// Received in new SYP at the day's rate (null when no rate known).
  final double? receivedSyp;

  /// Shown under the placeholder when lines exist but are incomplete.
  final String? payError;

  bool get hasFee => calc != null && calc!.fee > 0;
}

SaleFormPreview previewSale({
  required String priceText,
  required String weightText,
  required String feeText,
  required List<PayLineDraft> payLines,
  required String rateText,
  required double defaultRate,
  double? dayRate,
  bool feeUsd = false,
  Map<Currency, double> perUsd = const {},
}) {
  final w = parseNum(weightText);
  final p = parseNum(priceText);
  final pay = readPayments(payLines, rateText, defaultRate, perUsd: perUsd);
  final r = pay.sum;
  final wOk = w.isFinite && w > 0;
  final pOk = p.isFinite && p > 0;
  final fv = feeToGrams(parseNum(feeText), p, feeUsd);
  final fee = (fv.isFinite && fv > 0) ? fv : 0.0;
  final perGram = feeUsd && fee > 0 ? tx('= ${f4(fee)} غ/غ · ', tr('= {0} جم/جم · ', [f4(fee)])) : '= ';
  final feeNote = (fee > 0 && wOk) ? tx('$perGram${f4(fee * w)} غ على القطعة${pOk ? ' (≈ ${LocalCur.money(fee * w * p)})' : ''}', tr('{0}{1} جم على القطعة{2}', [perGram, f4(fee * w), pOk ? ' (≈ ${LocalCur.money(fee * w * p)})' : ''])) : '';
  final ready = pOk && wOk && r.isFinite;
  return SaleFormPreview(
    weightReading: wOk ? weightWords(w) : '',
    receivedText: pay.ok ? LocalCur.n2(r) : '',
    feeNote: feeNote,
    calc: ready ? calc(p, w, r, fee) : null,
    pay: pay,
    paymentsText: ready ? paymentsText(pay.lines, pay.rate, LiraMode.newLira, withTotal: true, money: LocalCur.money) : '',
    receivedSyp: (ready && dayRate != null) ? r * dayRate : null,
    payError: (!ready && pay.error != null && pay.lines.isNotEmpty) ? pay.error : null,
  );
}

/// Validated values ready to be saved (port of saveForm checks).
class SaleFormValues {
  const SaleFormValues({
    required this.date,
    required this.karat,
    required this.price,
    required this.weight,
    required this.received,
    required this.fee,
    required this.note,
    required this.customerId,
    required this.owed,
    required this.payments,
    required this.rate,
  });
  final String date;
  final int karat;
  final double price, weight, received, fee;
  final String note;
  final String? customerId;

  /// Remaining debt in USD (0 = none).
  final double owed;
  final List<PaymentLine> payments;
  final double rate;
}

/// Either an Arabic error or the validated values.
({String? error, SaleFormValues? values}) validateSale({
  required String date,
  required int karat,
  required String priceText,
  required String weightText,
  required String feeText,
  required List<PayLineDraft> payLines,
  required String rateText,
  required double defaultRate,
  required String note,
  required String? customerId,
  required String owedText,
  bool feeUsd = false,
  Map<Currency, double> perUsd = const {},
}) {
  final price = parseNum(priceText);
  final weight = parseNum(weightText);
  final pay = readPayments(payLines, rateText, defaultRate, perUsd: perUsd);
  final received = pay.sum;
  final feeRaw = feeText.trim();
  final fee = feeRaw.isEmpty ? 0.0 : feeToGrams(parseNum(feeRaw), price, feeUsd);
  String? e;
  if (date.isEmpty) {
    e = tr('اختر التاريخ');
  } else if (!(price > 0)) {
    e = tx('أدخل سعر الغرام', 'أدخل سعر الجرام');
  } else if (!(weight > 0)) {
    e = tr('أدخل وزن القطعة');
  } else if (!received.isFinite) {
    e = pay.error ?? tr('أدخل المبلغ المستلم');
  } else if (!(fee.isFinite && fee >= 0)) {
    e = tr('أجرة الورشة غير صحيحة');
  }
  final owedRaw = owedText.trim();
  final owed = owedRaw.isEmpty ? 0.0 : parseNum(owedRaw);
  final cid = (customerId == null || customerId.isEmpty) ? null : customerId;
  if (e == null && cid != null && !(owed.isFinite && owed >= 0)) e = tr('المبلغ المتبقي غير صحيح');
  if (e != null) return (error: e, values: null);
  return (
    error: null,
    values: SaleFormValues(
      date: date,
      karat: karat,
      price: price,
      weight: weight,
      received: received,
      fee: fee,
      note: note.trim(),
      customerId: cid,
      owed: cid == null ? 0 : owed,
      payments: pay.lines,
      rate: pay.rate,
    ),
  );
}

/// Workshop fee typed in \$ per gram → grams of gold per gram
/// (fee\$ ÷ today's gram price). Grams stay as typed.
double feeToGrams(double v, double price, bool usd) {
  if (!usd) return v;
  if (!(price.isFinite && price > 0)) return double.nan;
  return v / price;
}

/// One piece of a multi-piece sale (same customer, one window).
class BasketPiece {
  const BasketPiece({required this.karat, required this.price, required this.weight, required this.fee, required this.note});
  final int karat;
  final double price, weight;

  /// Fee in grams per gram (as saved on a sale).
  final double fee;
  final String note;

  /// Value used to split the basket's payments: grams × price incl. the fee.
  double get value => weight * price * (1 + fee);
}

/// Splits the basket's payment lines, total received and owed amount over
/// [pieces] in proportion to each piece's [BasketPiece.value]. Every piece
/// then saves as an ordinary sale with the unchanged calculation.
List<({List<PaymentLine> payments, double received, double owed})> splitBasket(
  List<BasketPiece> pieces,
  List<PaymentLine> lines,
  double received,
  double owed,
) {
  final total = pieces.fold<double>(0, (a, p) => a + p.value);
  return [
    for (final p in pieces)
      () {
        final share = total > 0 ? p.value / total : 1 / pieces.length;
        return (
          payments: [for (final l in lines) l.withAmount(l.amount * share)],
          received: received * share,
          owed: owed * share,
        );
      }(),
  ];
}

/// What a customer still owes (USD), worked out from the agreed total: used by
/// the forms where «المتبقي على العميل» is automatic.
class Settlement {
  const Settlement({required this.total, required this.paid});
  final double total, paid;

  /// Differences under one cent are rounding, not money.
  double _cut(double v) => v < 0.01 ? 0 : v;
  double get remaining => _cut(total - paid);

  /// Paid above the total: goes back to the customer.
  double get change => _cut(paid - total);
}

/// [typedTotal] null = the total was not typed: the pieces' value
/// (weight × gram price, with the workshop fee), or what was paid when that is
/// more (the difference is the shop's margin).
Settlement settle({required double piecesValue, required double paid, double? typedTotal}) {
  final p = paid.isFinite ? paid : 0.0;
  final v = piecesValue.isFinite ? piecesValue : 0.0;
  return Settlement(total: typedTotal ?? (p > v ? p : v), paid: p);
}
