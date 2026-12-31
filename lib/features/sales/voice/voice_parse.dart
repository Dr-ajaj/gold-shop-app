/// Reads a spoken sale («خاتم عيار 21 وزنه ثلاثة ونصف واستلمت 450 دولار»)
/// into the fields of the sale form. Arabic (formal or colloquial speech) and
/// English, in any order. What it can't tell stays empty, and the user checks
/// the form before saving.
library;

import 'package:gold_core/gold_core.dart';

class VoiceSale {
  const VoiceSale({required this.heard, this.name = '', this.karat, this.weight, this.price, this.paid, this.currency, this.customer = ''});
  final String heard;
  final String name;
  final int? karat;
  final double? weight;

  /// «سعر …» (the price of the piece), and «استلمت …» (what was received).
  final double? price;
  final double? paid;

  /// Null when no currency was said.
  final Currency? currency;
  final String customer;

  /// What goes into the payment line.
  double? get amount => paid ?? price;

  bool get isEmpty => name.isEmpty && karat == null && weight == null && amount == null;
}

const _numbers = <String, num>{
  'صفر': 0, 'احد': 1, 'اثني': 2, 'اثنا': 2, 'واحد': 1, 'وحده': 1, 'تنين': 2, 'اتنين': 2, 'اثنين': 2, 'اثنان': 2, 'تلاته': 3, 'ثلاثه': 3, 'تلات': 3, 'ثلاث': 3, //
  'اربعه': 4, 'اربع': 4, 'خمسه': 5, 'خمس': 5, 'سته': 6, 'ست': 6, 'سبعه': 7, 'سبع': 7, 'تمانيه': 8, 'ثمانيه': 8, 'تمان': 8, 'تسعه': 9, 'تسع': 9, //
  'عشره': 10, 'عشر': 10, 'حدعش': 11, 'اتناشر': 12, 'طنعش': 12, 'تلطعش': 13, 'اربطعش': 14, 'خمسطعش': 15, 'ستطعش': 16, 'سبعطعش': 17, 'تمنطعش': 18, 'تسعطعش': 19,
  'عشرين': 20, 'عشرون': 20, 'تلاتين': 30, 'ثلاثين': 30, 'ثلاثون': 30, 'اربعين': 40, 'اربعون': 40, 'خمسين': 50, 'خمسون': 50, 'ستين': 60, 'ستون': 60, //
  'سبعين': 70, 'سبعون': 70, 'تمانين': 80, 'ثمانين': 80, 'ثمانون': 80, 'تسعين': 90, 'تسعون': 90,
  'ميه': 100, 'مئه': 100, 'مايه': 100, 'مائه': 100, 'ميتين': 200, 'مئتين': 200, 'مئتان': 200, 'تلتميه': 300, 'ثلاثمئه': 300, 'ثلاثميه': 300, 'ثلاثمائه': 300,
  'اربعميه': 400, 'اربعمئه': 400, 'اربعمائه': 400, 'خمسميه': 500, 'خمسمئه': 500, 'خمسمائه': 500, 'ستميه': 600, 'ستمئه': 600, 'ستمائه': 600,
  'سبعميه': 700, 'سبعمئه': 700, 'سبعمائه': 700, 'تمنميه': 800, 'ثمانمئه': 800, 'ثمانمائه': 800, 'تسعميه': 900, 'تسعمئه': 900, 'تسعمائه': 900,
  'الف': 1000, 'الفين': 2000, 'مليون': 1000000,
  'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, //
  'fourteen': 14, 'eighteen': 18, 'twenty': 20, 'fifty': 50, 'hundred': 100, 'thousand': 1000,
};
const _fractions = <String, double>{'نص': 0.5, 'نصف': 0.5, 'ربع': 0.25, 'half': 0.5};
const _items = {
  'خاتم', 'محبس', 'دبله', 'اسواره', 'سواره', 'اساور', 'طقم', 'حلق', 'سلسال', 'سنسال', 'عقد', 'طوق', 'تعليقه', 'ليره', 'اونصه', //
  'ring', 'bracelet', 'necklace', 'earrings', 'set', 'bangle',
};
const _spelled = {
  'اسواره': 'أسوارة', 'الاسواره': 'الأسوارة', 'سواره': 'سوارة', 'دبله': 'دبلة', 'تعليقه': 'تعليقة', 'ليره': 'ليرة', //
  'الليره': 'الليرة', 'اونصه': 'أونصة', 'اساور': 'أساور',
};

/// What recognisers often write instead of the word said (already normalized).
const _misheard = <String, String>{
  'ستلمت': 'استلمت', 'استلمه': 'استلمت', 'دوله': 'دولار', 'دولا': 'دولار', 'تقم': 'طقم', 'وزنون': 'وزنه', 'عيان': 'عيار', 'غرامع': 'غرام', 'سوار': 'سوارة', 'ختم': 'خاتم', //
};

/// [w] as it was meant, keeping a joined «and» in front of it.
String _fixed(String w) {
  final whole = _misheard[w];
  if (whole != null) return whole;
  if (!w.startsWith('و')) return w;
  final rest = _misheard[w.substring(1)];
  return rest == null ? w : w[0] + rest;
}

class _Token {
  _Token.word(this.word) : number = null;
  _Token.number(this.number) : word = null;
  final String? word;
  double? number;
}

String _normalize(String s) {
  var t = s.toLowerCase();
  const digits = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    t = t.replaceAll(digits[i], '$i');
  }
  return t
      .replaceAll('٫', '.')
      .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAllMapped(RegExp(r'(\d),(\d{3})(?!\d)'), (m) => '${m[1]}${m[2]}')
      .replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}.${m[2]}')
      .replaceAll(r'$', ' دولار ')
      .replaceAll(RegExp(r'[،,؛;!؟?«»"]|\.(?!\d)'), ' ')
      .replaceAll(' شستلمت', 'ش استلمت')
      .replaceAll(RegExp(r'(?<=^|\s)ميه? تين(?=\s|$)'), 'ميتين')
      .replaceAllMapped(RegExp(r'(\d)([^\d.\s])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([^\d.\s])(\d)'), (m) => '${m[1]} ${m[2]}')
      .split(RegExp(r'\s+'))
      .map(_fixed)
      .join(' ')
      .trim();
}

final _digits = RegExp(r'^\d+(\.\d+)?$');
final _gramWord = RegExp(r'^(غرام|جرام|غ|g|gram|grams)$');
final _joinedKeyword = RegExp(
    r'^و(استلمت|واصل|دفع|دفعت|دفعلي|قبضت|سعر|بسعر|السعر|سعرو|سعره|سعرها|وزن|الوزن|وزنو|وزنه|وزنها|عيار|العيار|عيارو|عياره|عيارها|للزبون|للعميل|اسم)$');

/// Words to numbers, keeping the other words for names.
List<_Token> _tokens(String text) {
  final raw = _normalize(text).split(' ');
  final out = <_Token>[];
  double? cur;
  var add = false;
  void flush() {
    if (cur != null) out.add(_Token.number((cur! * 1000).round() / 1000));
    cur = null;
    add = false;
  }

  for (var i = 0; i < raw.length; i++) {
    var w = raw[i];
    if (w.isEmpty) continue;
    if (cur != null && (w == 'و' || w == 'and')) {
      add = true;
      continue;
    }
    var joined = false;
    if (w.startsWith('ب') && _numbers.containsKey(w.substring(1))) {
      flush();
      out.add(_Token.word('for')); // «بـ450» = the price
      w = w.substring(1);
    }
    // «ثلاثة غرامات ونصف» / «3 غرام ونص»
    final afterGrams = out.length > 1 && out.last.word != null && (_gramWord.hasMatch(out.last.word!) || out.last.word == 'غرامات') && out[out.length - 2].number != null;
    if (cur == null && afterGrams && w.startsWith('و') && _fractions.containsKey(w.substring(1))) {
      final t = out[out.length - 2];
      t.number = t.number! + _fractions[w.substring(1)]!;
      continue;
    }
    if (_joinedKeyword.hasMatch(w)) w = w.substring(1);
    if (cur != null && w.length > 1 && w.startsWith('و') && (_numbers.containsKey(w.substring(1)) || _fractions.containsKey(w.substring(1)))) {
      w = w.substring(1);
      joined = true;
    }
    if (_digits.hasMatch(w)) {
      final v = double.parse(w);
      // «450 و 50» / «ألف و200»
      if (cur != null && (add || joined) && cur! >= 1000 && v < 1000) {
        cur = cur! + v;
        add = false;
      } else {
        flush();
        cur = v;
      }
      continue;
    }
    if (cur != null && (w == 'فاصله' || w == 'فاصل' || w == 'point') && i + 1 < raw.length) {
      final next = raw[i + 1];
      final v = RegExp(r'^\d+$').hasMatch(next) ? next : _numbers[next]?.toString();
      if (v != null) {
        cur = double.parse('${cur!.truncate()}.$v');
        i++;
        continue;
      }
    }
    final frac = _fractions[w];
    if (frac != null && cur != null && (joined || add)) {
      cur = cur! + frac;
      add = false;
      continue;
    }
    if (frac != null && cur == null) {
      cur = frac;
      continue;
    }
    final n = _numbers[w]?.toDouble();
    if (n != null) {
      final c = cur;
      if (c == null) {
        cur = n;
      } else if (w == 'عشر' && c >= 1 && c <= 9 && !joined && !add) {
        cur = c + 10; // «ثمانية عشر»
      } else if (n == 100 && c < 10) {
        cur = c * 100;
      } else if (n >= 1000 && c < 1000) {
        cur = c * n;
      } else if (joined || add || (c >= 100 && n < c && c % 100 == 0)) {
        cur = c + n;
      } else {
        flush();
        cur = n;
      }
      add = false;
      continue;
    }
    flush();
    out.add(_Token.word(w));
  }
  flush();
  return out;
}

/// [more] = karats the hub added to the shop's five (v204).
VoiceSale parseVoiceSale(String text, {Iterable<int> more = const []}) {
  final t = _tokens(text);
  final used = <int>{};
  bool isWord(int i, RegExp re) => i < t.length && t[i].word != null && re.hasMatch(t[i].word!);
  double? after(RegExp re, [bool Function(double)? ok]) {
    for (var i = 0; i < t.length; i++) {
      if (!isWord(i, re)) continue;
      for (var j = i + 1; j <= i + 3 && j < t.length; j++) {
        final n = t[j].number;
        if (n != null && !used.contains(j) && (ok == null || ok(n))) {
          used.add(j);
          return n;
        }
      }
    }
    return null;
  }

  double? before(RegExp re) {
    for (var i = 1; i < t.length; i++) {
      final n = t[i - 1].number;
      if (isWord(i, re) && n != null && !used.contains(i - 1)) {
        used.add(i - 1);
        return n;
      }
    }
    return null;
  }

  bool isKarat(double n) => n == n.truncateToDouble() && (karats.contains(n.toInt()) || more.contains(n.toInt()));
  var karat = after(RegExp(r'^(عيار|العيار|عياره|عيارو|عيارها|karat|carat)$'), isKarat);
  karat ??= before(RegExp(r'^(قيراط|k|karat|carat)$'));
  var weight = after(RegExp(r'^(وزن|الوزن|وزنه|وزنو|وزنها|بوزن|weight|weighs)$'));
  weight ??= before(RegExp(r'^(غرام|جرام|غ|غرامات|g|gram|grams)$'));
  final paid = after(RegExp(r'^(استلمت|واصل|دفع|دفعت|دفعلي|قبضت|المستلم|مستلم|received|paid)$'));
  var price = after(RegExp(r'^(سعر|السعر|بسعر|سعره|سعرو|سعرها|حقه|حقو|حقها|المبلغ|price|for)$'));
  price ??= before(RegExp(r'^(دولار|دولارا|ليره|dollars|dollar|usd)$'));

  var name = '';
  final stop = RegExp(r'^(عيار.*|العيار|وزن.*|الوزن|بوزن|سعر.*|السعر|بسعر|للزبون|للعميل|اسم|استلمت|واصل|دفع|ب|karat|weight|price|for|customer|and|و)$');
  for (var i = 0; i < t.length; i++) {
    final w = t[i].word;
    if (w == null || !_items.contains(w.replaceFirst(RegExp('^ال'), ''))) continue;
    final parts = [w];
    for (var j = i + 1; j < t.length && t[j].word != null && !stop.hasMatch(t[j].word!) && parts.length < 3; j++) {
      parts.add(t[j].word!);
    }
    name = parts.map((p) => _spelled[p] ?? p).join(' ');
    final k = i + parts.length;
    if (karat == null && k < t.length && t[k].number != null && !used.contains(k) && isKarat(t[k].number!)) {
      karat = t[k].number;
      used.add(k);
    }
    break;
  }
  var customer = '';
  for (var i = 0; i < t.length; i++) {
    if (!isWord(i, RegExp(r'^(للزبون|للعميل|الزبون|العميل|customer)$'))) continue;
    final parts = <String>[];
    for (var j = i + 1; j < t.length && t[j].word != null && !stop.hasMatch(t[j].word!) && parts.length < 2; j++) {
      parts.add(t[j].word!);
    }
    customer = parts.join(' ');
    break;
  }

  int? rest(bool Function(double) ok) {
    for (var i = 0; i < t.length; i++) {
      final n = t[i].number;
      if (n != null && !used.contains(i) && ok(n)) {
        used.add(i);
        return i;
      }
    }
    return null;
  }

  if (karat == null) {
    final i = rest(isKarat);
    if (i != null) karat = t[i].number;
  }
  if (weight == null) {
    final i = rest((n) => n < 500);
    if (i != null) weight = t[i].number;
  }
  if (price == null && paid == null) {
    final i = rest((_) => true);
    if (i != null) price = t[i].number;
  }

  final lower = _normalize(text);
  final currency = RegExp('دولار|dollar|usd').hasMatch(lower)
      ? Currency.usd
      : RegExp(r'ليره سوري|syrian|ليره$').hasMatch(lower)
          ? Currency.syp
          : RegExp('ريال|riyal').hasMatch(lower)
              ? Currency.sar
              : null;

  return VoiceSale(
    heard: text.trim(),
    name: name,
    karat: karat != null && isKarat(karat) ? karat.toInt() : null,
    weight: weight,
    price: price,
    paid: paid,
    currency: currency,
    customer: customer,
  );
}

/// The one customer whose name matches what was said (hamza and taa marbuta
/// ignored), or null.
String? voiceCustomer(String said, Iterable<(String id, String name)> customers) {
  if (said.isEmpty) return null;
  final q = _normalize(said);
  final hits = [for (final c in customers) if (_normalize(c.$2) == q) c.$1];
  if (hits.length == 1) return hits.first;
  final loose = [for (final c in customers) if (_normalize(c.$2).contains(q)) c.$1];
  return loose.length == 1 ? loose.first : null;
}
