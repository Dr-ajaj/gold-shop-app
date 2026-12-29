import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';

/// One (method, currency) drawer of the daily cash close.
class CashBucket {
  const CashBucket(this.key, this.method, this.currency, this._label);

  /// Key stored in `cash_closes.expected/counted`: `usd_cash`, `syp_cash`,
  /// `shamcash`, `card` (USD) and `shamcash_syp`, `card_syp`.
  final String key;
  final PayMethod method;
  final Currency currency;
  /// Arabic name; [label] is what is shown.
  final String _label;
  String get label => tr(_label);

  bool get isSyp => currency == Currency.syp;

  /// Unit shown beside the counted input.
  String get unit => switch (currency) {
    Currency.syp => tr('ل.س جديدة'),
    Currency.usd => r'$',
    Currency.sar => tr('ر.س'),
    Currency.eur => '€',
  };

  /// Cash drawers always show; the other methods only when something was paid that way.
  bool get alwaysShown => method == PayMethod.cash;
}

/// USD cash, SYP cash, شام كاش, بطاقة (SYP variants only appear when used).
const cashBuckets = [
  CashBucket('usd_cash', PayMethod.cash, Currency.usd, 'كاش دولار'),
  CashBucket('syp_cash', PayMethod.cash, Currency.syp, 'كاش ليرة'),
  CashBucket('shamcash', PayMethod.shamcash, Currency.usd, r'شام كاش ($)'),
  CashBucket('shamcash_syp', PayMethod.shamcash, Currency.syp, 'شام كاش (ل.س)'),
  CashBucket('card', PayMethod.card, Currency.usd, r'بطاقة بنك ($)'),
  CashBucket('card_syp', PayMethod.card, Currency.syp, 'بطاقة بنك (ل.س)'),
];

/// Drawers of the Saudi showcase: one per method in riyal, plus the foreign
/// currencies (shown only when something was paid that way).
final saudiBuckets = [
  // Built once, in Arabic: [CashBucket.label] gives the shown name.
  for (final m in _saudiMethods)
    for (final (cur, name) in [(Currency.sar, 'ريال'), (Currency.usd, 'دولار'), (Currency.eur, 'يورو')])
      CashBucket(m == PayMethod.cash && cur == Currency.usd ? 'usd_cash' : '${m.key}_${cur.code.toLowerCase()}', m, cur, '${Terms.inArabic(() => m.labelAr)} ($name)'),
];

const _saudiMethods = [
  PayMethod.cash, PayMethod.mada, PayMethod.visa, PayMethod.mastercard, PayMethod.amex, PayMethod.tamara, PayMethod.tabby, //
];

final _allBuckets = [...cashBuckets, ...saudiBuckets.where((b) => b.key != 'usd_cash')];

String bucketKeyOf(PayMethod method, Currency currency) {
  final m = method == PayMethod.change ? PayMethod.cash : method;
  return _allBuckets.firstWhere((b) => b.method == m && b.currency == currency).key;
}

/// Records of one day that took money out.
typedef MoneyOut = ({Iterable<Purchase> purchases, Iterable<ScrapPurchase> scrap, Iterable<Expense> expenses});

/// Workshop money of one day (the Saudi base; all USD, all through the cash
/// drawer): paid upfront on orders taken that day ([advancesIn]), the part of
/// a delivered order's sale that was paid upfront on an earlier day and is
/// already counted there ([advancesApplied]), the rest of repairs collected
/// at delivery ([repairsPaid]) and cash wages paid to workshops ([wagesOut]).
class ToolsCash {
  const ToolsCash({this.advancesIn = 0, this.advancesApplied = 0, this.repairsPaid = 0, this.wagesOut = 0});
  final double advancesIn, advancesApplied, repairsPaid, wagesOut;

  static const none = ToolsCash();

  /// Into the drawer (+) or out of it (−).
  double get net => advancesIn - advancesApplied + repairsPaid - wagesOut;
  bool get isEmpty => advancesIn == 0 && advancesApplied == 0 && repairsPaid == 0 && wagesOut == 0;
}

/// Cash in the shop's own currency: the default way of paying.
PaidBy get cashDrawer => LocalCur.saudi ? PaidBy(PayMethod.cash, Currency.sar, LocalCur.sarPerUsd) : const PaidBy(PayMethod.cash, Currency.usd);

/// Drawers offered for «طريقة الدفع» of a purchase or an expense.
List<CashBucket> get payOutBuckets => LocalCur.saudi
    ? [for (final b in saudiBuckets) if (b.currency == Currency.sar && const {PayMethod.cash, PayMethod.mada, PayMethod.visa, PayMethod.mastercard}.contains(b.method)) b]
    : [for (final b in cashBuckets) if (b.method == PayMethod.cash || b.currency == Currency.usd) b];

/// Expected amount per bucket from the day's sale payments.
///
/// The "الباقي للزبون" (change) line comes out of the cash drawer of its currency.
/// The part of a sale left as a debt is not in the payment lines, so unpaid
/// debts are never counted as money in the drawer; money paid back against a
/// debt that day ([dayDebtPayments]) goes into the drawer of its method and
/// currency. What the shop paid that day comes out of the drawer it was paid
/// from: [purchases], [scrap] and [expenses]. The old gold of an exchange is
/// not money out: only the difference passed through the drawer, and it is
/// already in the sale's own lines. [tools]: the workshop money of the day
/// (Saudi base), through the cash drawer.
Map<String, double> expectedByBucket(
  Iterable<Sale> daySales, [
  Iterable<DebtPayment> dayDebtPayments = const [],
  MoneyOut out = const (purchases: [], scrap: [], expenses: []),
  ToolsCash tools = ToolsCash.none,
]) {
  final exp = {for (final b in cashBuckets) b.key: 0.0};
  for (final s in daySales.where((s) => s.counts)) {
    for (final l in s.lines) {
      final key = bucketKeyOf(l.method, l.currency);
      exp[key] = (exp[key] ?? 0) + (l.isChange ? -l.amount : l.amount);
    }
  }
  for (final p in dayDebtPayments) {
    final key = bucketKeyOf(p.method, p.currency);
    exp[key] = (exp[key] ?? 0) + p.amount;
  }
  void paid(PaidBy? by, double usd) {
    final p = by ?? cashDrawer;
    final amount = p.amount(usd);
    if (!amount.isFinite) return;
    final key = bucketKeyOf(p.method, p.currency);
    exp[key] = (exp[key] ?? 0) - amount;
  }

  for (final p in out.purchases.where((p) => p.exchangeId == null)) {
    paid(p.paidBy, p.total);
  }
  for (final s in out.scrap) {
    paid(s.paidBy, s.total);
  }
  for (final e in out.expenses) {
    paid(e.paidBy, e.amountUsd);
  }
  if (!tools.isEmpty) paid(null, -tools.net);
  return exp;
}

/// Buckets to display for the day.
List<CashBucket> visibleBuckets(Map<String, double> expected, {bool saudi = false}) {
  bool used(CashBucket b) => (expected[b.key] ?? 0).abs() > 1e-9;
  if (!saudi) return cashBuckets.where((b) => b.alwaysShown || used(b)).toList();
  return [
    ...saudiBuckets.where((b) => (b.alwaysShown && b.currency == Currency.sar) || used(b)),
    ...cashBuckets.where((b) => b.key != 'usd_cash' && used(b)),
  ];
}

/// counted − expected.
double cashDiff(double counted, double expected) => counted - expected;

/// Inside rounding tolerance (half a cent / half a piastre).
bool isBalanced(double diff) => diff.abs() < 0.005;

/// `+1.50`, `-2.00`, `0.00 ✓` (SYP uses [fmtL]).
String diffText(double diff, {required bool syp}) {
  final n = syp ? fmtL(diff) : f2(diff);
  return '${diff > 0 ? '+' : ''}$n${isBalanced(diff) ? ' ✓' : ''}';
}

/// Differences found when saving: `label diff` for every counted bucket that is off.
List<String> closeDifferences({
  required Map<String, double> counted,
  required Map<String, double> expected,
}) {
  final out = <String>[];
  for (final b in _allBuckets) {
    final c = counted[b.key];
    if (c == null) continue;
    final d = cashDiff(c, expected[b.key] ?? 0);
    if (!isBalanced(d)) out.add('${b.label} ${b.isSyp ? fmtL(d) : f2(d)}');
  }
  return out;
}
