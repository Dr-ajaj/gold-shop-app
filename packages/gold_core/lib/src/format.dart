/// Display helpers that match the JS page digit for digit.
library;

import 'js_num.dart';
import 'num_mask.dart';
import 'terms.dart';

// Every display formatter answers [NumMask.text] while [NumMask.on].

/// `n.toFixed(2)` with the page's non-finite guard (→ 0).
String f2(num? n) => NumMask.on ? NumMask.text : _fin(n).toStringAsFixed(2);

/// `n.toFixed(4)` with the page's non-finite guard (→ 0).
String f4(num? n) => NumMask.on ? NumMask.text : _fin(n).toStringAsFixed(4);

/// Weight display (2 dp).
String fw(num? g) => f2(g);

/// Rounded integer with `,` thousands separators (JS `fInt`).
String fInt(num n) => NumMask.on ? NumMask.text : _group(jsRound(n.toDouble()).toInt().toString());

/// Signed 4-dp grams (JS `sg`): "+0.1234", "-0.1234", "0.0000".
String sg(num? n) {
  if (NumMask.on) return NumMask.text;
  final v = (n == null || n.isNaN) ? 0.0 : n.toDouble();
  final t = v.toStringAsFixed(4);
  if (double.parse(t) == 0) return '0.0000';
  return (v > 0 ? '+' : '') + t;
}

double _fin(num? n) => (n != null && n.isFinite) ? n.toDouble() : 0.0;

String _group(String digits) {
  final neg = digits.startsWith('-');
  final d = neg ? digits.substring(1) : digits;
  final b = StringBuffer();
  for (var i = 0; i < d.length; i++) {
    if (i > 0 && (d.length - i) % 3 == 0) b.write(',');
    b.write(d[i]);
  }
  return (neg ? '-' : '') + b.toString();
}

/// Shortest round-trip decimal of [v] rounded half-away-from-zero to [dp]
/// places with trailing zeros dropped — the same as JS
/// `toLocaleString('en-US', {maximumFractionDigits: dp})` without grouping.
String _roundShortest(double v, int dp) {
  if (v == 0) return '0';
  final neg = v < 0;
  var s = v.abs().toString();
  if (s.contains('e')) {
    // expand exponent form
    s = _expand(s);
  }
  var parts = s.split('.');
  var intPart = parts[0];
  var frac = parts.length > 1 ? parts[1] : '';
  if (frac.length > dp) {
    final roundUp = frac.codeUnitAt(dp) >= 0x35; // '5'
    var digits = (intPart + frac.substring(0, dp)).split('').map(int.parse).toList();
    if (roundUp) {
      var i = digits.length - 1;
      while (i >= 0) {
        if (digits[i] == 9) {
          digits[i] = 0;
          i--;
        } else {
          digits[i]++;
          break;
        }
      }
      if (i < 0) digits.insert(0, 1);
    }
    final all = digits.join();
    intPart = all.substring(0, all.length - dp);
    frac = all.substring(all.length - dp);
  }
  frac = frac.replaceFirst(RegExp(r'0+$'), '');
  intPart = intPart.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (intPart.isEmpty) intPart = '0';
  final out = frac.isEmpty ? intPart : '$intPart.$frac';
  if (out == '0') return '0';
  return (neg ? '-' : '') + out;
}

String _expand(String s) {
  final m = RegExp(r'^(\d)(?:\.(\d+))?e([+-]\d+)$').firstMatch(s)!;
  final digits = m.group(1)! + (m.group(2) ?? '');
  final exp = int.parse(m.group(3)!);
  final point = 1 + exp;
  if (point <= 0) return '0.${'0' * -point}$digits';
  if (point >= digits.length) return digits + '0' * (point - digits.length);
  return '${digits.substring(0, point)}.${digits.substring(point)}';
}

String _groupDecimal(String s) {
  final neg = s.startsWith('-');
  final body = neg ? s.substring(1) : s;
  final p = body.split('.');
  final g = _group(p[0]);
  return (neg ? '-' : '') + (p.length > 1 ? '$g.${p[1]}' : g);
}

/// New Syrian lira amount: thousands separators, at most 2 decimals
/// (JS `fmtL`).
String fmtL(num? n) {
  if (NumMask.on) return NumMask.text;
  final v = (n == null || n.isNaN) ? 0.0 : n.toDouble();
  return _groupDecimal(_roundShortest(v, 2));
}

/// A business count (operations, invoices, customers…) for display.
String fCount(num n) => NumMask.on ? NumMask.text : '$n';

/// Old-lira integer for a new-lira amount (old = new × 100, JS Math.round).
int oldLiraOf(num newLira) => jsRound(newLira.toDouble() * 100).toInt();

/// Old-lira integer formatted with separators.
String fmtOldL(num newLira) => NumMask.on ? NumMask.text : _group(oldLiraOf(newLira).toString());

/// How SYP amounts are shown (setting).
enum LiraMode { newLira, oldLira, both }

/// Text form used in payment lines / invoices (JS `lira`).
String liraText(num n, LiraMode mode) {
  final nw = tr('{0} ل.س جديدة', [fmtL(n)]);
  final od = fmtOldL(n);
  switch (mode) {
    case LiraMode.newLira:
      return nw;
    case LiraMode.oldLira:
      return tr('{0} ل.س قديمة', [od]);
    case LiraMode.both:
      return tr('{0} · {1} قديمة', [nw, od]);
  }
}

/// Number-only form (JS `liraNum`, without HTML). For [LiraMode.both]
/// returns "new · old قديمة".
String liraNumText(num n, LiraMode mode) {
  switch (mode) {
    case LiraMode.oldLira:
      return fmtL(n * 100);
    case LiraMode.newLira:
      return fmtL(n);
    case LiraMode.both:
      return tr('{0} · {1} قديمة', [fmtL(n), fmtL(n * 100)]);
  }
}
