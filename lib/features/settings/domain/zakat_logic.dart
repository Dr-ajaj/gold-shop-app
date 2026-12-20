/// حاسبة زكاة الذهب: النصاب 85 غرام ذهب صافي (عيار 24)، والزكاة ربع العشر (2.5%)
/// بعد مرور حول قمري كامل. كل عيار بيتحوّل لصافي: الوزن × العيار ÷ 24.
library;

const zakatNisabPureGrams = 85.0;
const zakatRate = 0.025;
const zakatKarats = [24, 22, 21, 18];

class ZakatResult {
  const ZakatResult({this.nisab = zakatNisabPureGrams, required this.pureGrams, required this.zakatPureGrams, required this.reachesNisab, this.valueUsd, this.zakatUsd});

  /// Total pure (24) grams held.
  final double pureGrams;

  /// Zakat due, in pure (24) grams (0 below the nisab).
  final double zakatPureGrams;
  final bool reachesNisab;

  /// Market value of everything / of the zakat, from the 24 gram price (null without prices).
  final double? valueUsd;
  final double? zakatUsd;

  /// Minimum used (default [zakatNisabPureGrams], editable by the user).
  final double nisab;

  double get missingForNisab => reachesNisab ? 0 : nisab - pureGrams;
}

/// [gramsByKarat]: weight held per karat. [usdPerPureGram]: price of one 24 gram.
ZakatResult computeZakat(Map<int, double> gramsByKarat, {double? usdPerPureGram, double nisab = zakatNisabPureGrams}) {
  var pure = 0.0;
  gramsByKarat.forEach((k, g) {
    if (g.isFinite && g > 0) pure += g * k / 24;
  });
  final reaches = pure >= nisab;
  final due = reaches ? pure * zakatRate : 0.0;
  final p = usdPerPureGram;
  return ZakatResult(
    nisab: nisab,
    pureGrams: pure,
    zakatPureGrams: due,
    reachesNisab: reaches,
    valueUsd: p == null ? null : pure * p,
    zakatUsd: p == null ? null : due * p,
  );
}

/// الحول: سنة هجرية = 354 يوماً تقريباً من تاريخ امتلاك النصاب.
const zakatHawlDays = 354;

/// Due date of the zakat for gold owned since [since].
DateTime zakatDueDate(DateTime since) => DateTime(since.year, since.month, since.day + zakatHawlDays);

/// Days left until [zakatDueDate] (0 or less = due now).
int zakatDaysLeft(DateTime since, DateTime today) =>
    zakatDueDate(since).difference(DateTime(today.year, today.month, today.day)).inDays;

/// عملة عرض النتيجة. [perUsd]: كم وحدة تساوي دولاراً واحداً (سعر الربط الرسمي).
/// الليرة السورية تأخذ سعر الصرف من أسعار التطبيق (perUsd = null).
class ZakatCurrency {
  const ZakatCurrency(this.code, this.name, this.symbol, this.perUsd, {this.approx = false});
  final String code;
  final String name;
  final String symbol;
  final double? perUsd;

  /// Not pegged (floats against a basket): the rate is approximate.
  final bool approx;
}

const zakatCurrencies = [
  ZakatCurrency('USD', 'دولار أمريكي', r'$', 1),
  ZakatCurrency('SYP', 'ليرة سورية', 'ل.س', null),
  ZakatCurrency('SAR', 'ريال سعودي', 'ر.س', 3.75),
  ZakatCurrency('AED', 'درهم إماراتي', 'د.إ', 3.6725),
  ZakatCurrency('QAR', 'ريال قطري', 'ر.ق', 3.64),
  ZakatCurrency('KWD', 'دينار كويتي', 'د.ك', 0.307, approx: true),
  ZakatCurrency('BHD', 'دينار بحريني', 'د.ب', 0.376),
  ZakatCurrency('OMR', 'ريال عماني', 'ر.ع', 0.3845),
  ZakatCurrency('JOD', 'دينار أردني', 'د.أ', 0.709),
];
