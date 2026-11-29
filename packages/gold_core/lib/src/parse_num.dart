/// Port of `parseNum` from the owner's page.
///
/// Accepts Arabic-Indic (٠-٩) and Persian (۰-۹) digits, and `٫` `,` `،` as
/// the decimal separator. Whitespace anywhere is removed. Returns
/// [double.nan] for empty / invalid input (like the JS original).
library;

const _arDigits = '٠١٢٣٤٥٦٧٨٩';
const _faDigits = '۰۱۲۳۴۵۶۷۸۹';
final _valid = RegExp(r'^-?\d*\.?\d*$');
final _ws = RegExp(r'\s');
final _sep = RegExp('[٫,،]');

/// Replaces Arabic-Indic and Persian digits with ASCII digits.
String normDigits(String t) {
  final b = StringBuffer();
  for (final r in t.runes) {
    final ch = String.fromCharCode(r);
    var i = _arDigits.indexOf(ch);
    if (i < 0) i = _faDigits.indexOf(ch);
    b.write(i >= 0 ? '$i' : ch);
  }
  return b.toString();
}

double parseNum(Object? input) {
  if (input == null) return double.nan;
  var s = normDigits(input.toString().trim()).replaceAll(_sep, '.').replaceAll(_ws, '');
  if (s.isEmpty || !_valid.hasMatch(s) || s == '.' || s == '-') {
    return double.nan;
  }
  // JS parseFloat accepts "5." , ".5", "-.5"; make them explicit for Dart.
  if (s == '-.') return double.nan;
  if (s.endsWith('.')) s = '${s}0';
  if (s.startsWith('-.')) s = '-0${s.substring(1)}';
  if (s.startsWith('.')) s = '0$s';
  return double.parse(s);
}
