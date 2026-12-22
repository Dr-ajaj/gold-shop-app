/// Row builders of the ledger export — a port of the owner's `exportRows`,
/// `exportPurchases` and `exportComparison`, plus the payment columns.
///
/// Both the Excel and the PDF export read these, so their numbers can never
/// disagree.
library;

import 'package:gold_shop_app/core/widgets/display_currency.dart';
import '../../data/data.dart';
import 'export_models.dart';

/// Owner's 16 ledger headers.
List<String> get ledgerHead => [
  'التاريخ', 'اليوم', 'القطعة', 'العيار', tx('سعر الغرام', 'سعر الجرام'), tx('الوزن (غ)', 'الوزن (جم)'), 'القراءة', 'المبلغ المستلم', //
  tx('قيمة الدهب', 'قيمة الذهب'), 'الربح الإجمالي \$', tx('سعر بيع الغرام (شامل الأجور)', 'سعر بيع الجرام (شامل الأجور)'), tx('أجور الغرام \$', 'أجور الجرام \$'),
  tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), tx('أجرة الورشة (غ/غ)', 'أجرة الورشة (جم/جم)'), tx('الربح الإجمالي (غرام)', 'الربح الإجمالي (جرام)'), tx('أجور الورشة الإجمالية (غرام)', 'أجور الورشة الإجمالية (جرام)'),
];

/// The 9 payment columns appended after the owner's 16.
List<String> get paymentHead => [
  'تفاصيل الدفع', 'كاش \$', 'كاش ل.س جديدة', 'شام كاش \$', 'شام كاش ل.س جديدة', //
  'بطاقة \$', 'بطاقة ل.س جديدة', tx('الباقي للزبون \$', 'الباقي للعميل \$'), 'سعر السوق ل.س جديدة/\$',
];

List<String> get purchaseHead => ['التاريخ', 'اليوم', tx('سعر الغرام \$', 'سعر الجرام \$'), tx('الوزن المشترى (غ)', 'الوزن المشترى (جم)'), 'الإجمالي \$'];

List<String> get compareHead => [
  'الشهر', tx('الوزن المباع (غ)', 'الوزن المباع (جم)'), 'المقبوض من المبيعات \$', tx('الوزن المشترى (غ)', 'الوزن المشترى (جم)'), 'قيمة المشتريات \$', //
  'متوسط سعر الشراء \$', tx('فرق الوزن (غ)', 'فرق الوزن (جم)'), tx('الربح الإضافي من فرق التعويض (غ)', 'الربح الإضافي من فرق التعويض (جم)'),
];

/// [head] with the currency the amounts are written in.
List<String> localHead(List<String> head) => [for (final h in head) h.replaceAll(r'$', LocalCur.sym)];

/// [paymentHead], or one column per Saudi payment method (converted to the
/// shop's currency; the change is taken off the cash).
List<String> get localPaymentHead => LocalCur.saudi
    ? ['تفاصيل الدفع', for (final m in _saudiColumns) '${m.labelAr} ${LocalCur.sym}', 'سعر الدولار']
    : paymentHead;

const _saudiColumns = [
  PayMethod.cash, PayMethod.mada, PayMethod.visa, PayMethod.mastercard, PayMethod.amex, PayMethod.tamara, PayMethod.tabby, //
];

/// One sale of the ledger with its computed figures.
class LedgerRow {
  LedgerRow(this.sale, this.c, this.options)
      : day = dayNameAr(sale.date),
        reading = weightWords(sale.weight);

  final Sale sale;
  final SaleCalc c;
  final ExportOptions options;
  final String day;
  final String reading;

  double get rate => options.rateOf(sale);

  /// Weight rounded to centi-grams (`Math.round(w*100)/100`).
  double get weight2 => jsRound(sale.weight * 100) / 100;

  List<PaymentLine> get lines => sale.lines;

  /// Payments as one short text (no total), e.g. "100.00 $ كاش + …".
  String get payText => paymentsText(lines, rate, options.liraMode, money: LocalCur.money);

  double _sum(PayMethod m, Currency cur) =>
      lines.where((l) => l.method == m && l.currency == cur).fold(0.0, (a, l) => a + l.amount);

  double get changeUsd => -lines.where((l) => l.isChange).fold(0.0, (a, l) => a + l.usd(rate));

  double _saudiSum(PayMethod m) => LocalCur.value(
    lines.where((l) => l.method == m || (m == PayMethod.cash && l.isChange)).fold(0.0, (a, l) => a + l.usd(rate)),
  );

  /// Owner's 16 cells (same indices) + 9 payment cells.
  List<Object> get cells => [
        sale.date, day, sale.note, sale.karat, LocalCur.value(sale.price), weight2, reading, LocalCur.value(sale.receivedUsd), //
        LocalCur.value(c.base), LocalCur.value(c.grossUSD), LocalCur.value(c.sellPerGram), LocalCur.value(c.markupPerGram), c.net, c.fee, c.grossGrams, c.feeGrams,
        payText,
        if (LocalCur.saudi) ...[for (final m in _saudiColumns) _saudiSum(m), LocalCur.sarPerUsd]
        else ...[
        _sum(PayMethod.cash, Currency.usd), _sum(PayMethod.cash, Currency.syp),
        _sum(PayMethod.shamcash, Currency.usd), _sum(PayMethod.shamcash, Currency.syp),
        _sum(PayMethod.card, Currency.usd), _sum(PayMethod.card, Currency.syp),
        changeUsd, rate,
        ],
      ];
}

class Ledger {
  Ledger(this.rows, this.tot);
  final List<LedgerRow> rows;

  /// Totals row: owner's 16 cells (blank where the owner leaves them blank)
  /// then the 9 payment totals.
  final List<Object> tot;
  int get count => rows.length;

  double get weight => tot[5] as double;
  double get received => tot[7] as double;
  double get base => tot[8] as double;
  double get profit => tot[9] as double;
  double get net => tot[12] as double;
}

Ledger buildLedger(ExportData data, String from, String to, ExportOptions options) {
  final list = data.salesIn(from, to);
  final rows = [for (final s in list) LedgerRow(s, s.calc_, options)];
  final tot = <Object>['المجموع', '', '', '', '', sumWeights(list.map((s) => s.weight)), '', 0.0, 0.0, 0.0, '', '', 0.0, '', 0.0, 0.0];
  for (final r in rows) {
    for (final i in const [7, 8, 9, 12, 14, 15]) {
      tot[i] = (tot[i] as double) + (r.cells[i] as num).toDouble();
    }
  }
  final pay = List<double>.filled(7, 0);
  for (final r in rows) {
    for (var k = 0; k < 7; k++) {
      pay[k] += (r.cells[17 + k] as num).toDouble();
    }
  }
  tot.addAll(['', ...pay, '']);
  return Ledger(rows, tot);
}

class PurchaseSheet {
  PurchaseSheet(this.rows, this.tot);
  final List<List<Object>> rows;
  final List<Object> tot;
}

PurchaseSheet buildPurchases(ExportData data, String from, String to) {
  final list = data.purchasesIn(from, to);
  final rows = <List<Object>>[
    for (final p in list) [p.date, dayNameAr(p.date), LocalCur.value(p.price), p.weight, LocalCur.value(p.input.totalOrComputed)],
  ];
  final w = rows.fold(0.0, (a, r) => a + (r[3] as double));
  final v = rows.fold(0.0, (a, r) => a + (r[4] as double));
  return PurchaseSheet(rows, ['المجموع (السعر = المتوسط المرجّح)', '', w > 0 ? v / w : '', w, v]);
}

/// `yyyy-mm` list from [from] to [to] inclusive.
List<String> monthsBetween(String from, String to) {
  final out = <String>[];
  var y = int.parse(from.substring(0, 4)), m = int.parse(from.substring(5, 7));
  final ey = int.parse(to.substring(0, 4)), em = int.parse(to.substring(5, 7));
  while (y < ey || (y == ey && m <= em)) {
    out.add('$y-${m.toString().padLeft(2, '0')}');
    m++;
    if (m > 12) {
      m = 1;
      y++;
    }
  }
  return out;
}

class CompareSheet {
  CompareSheet(this.rows, this.tot);
  final List<List<Object>> rows;
  final List<Object> tot;
}

CompareSheet buildComparison(ExportData data, String from, String to) {
  final salesL = data.salesIn(from, to).map((x) => x.monthSale).toList();
  final purchL = data.purchasesIn(from, to).map((x) => x.input).toList();
  final rows = <List<Object>>[
    for (final ym in monthsBetween(from, to))
      () {
        final c = monthCompare(salesL, purchL, ym);
        return <Object>[ym, c.soldW, LocalCur.value(c.received), c.boughtW, LocalCur.value(c.boughtV), c.avg == null ? '' : LocalCur.value(c.avg!), c.diff, c.extra];
      }(),
  ];
  double sum(int i) => rows.fold(0.0, (a, r) => a + (r[i] as double));
  final bw = sum(3), bv = sum(4);
  return CompareSheet(rows, ['المجموع', sum(1), sum(2), bw, bv, bw > 0 ? bv / bw : '', sum(6), sum(7)]);
}
