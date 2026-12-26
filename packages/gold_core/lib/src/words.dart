/// Arabic number and weight readings (port of numWords / weightWords).
library;

import 'js_num.dart';
import 'num_mask.dart';
import 'terms.dart';

const _daysAr = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const _monthsShop = [
  'كانون الثاني', 'شباط', 'آذار', 'نيسان', 'أيار', 'حزيران', //
  'تموز', 'آب', 'أيلول', 'تشرين الأول', 'تشرين الثاني', 'كانون الأول',
];
const _monthsSaudi = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', //
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];
List<String> get daysAr => Terms.english ? _daysEn : _daysAr;
List<String> get monthsAr => Terms.english ? _monthsEn : Terms.saudi ? _monthsSaudi : _monthsShop;

/// «أيام» after 3–10, «يوم» otherwise; day/days in English.
String dayUnit(int d) => Terms.english ? (d == 1 ? 'day' : 'days') : (d >= 3 && d <= 10 ? 'أيام' : 'يوم');

const _daysEn = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const _monthsEn = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _onesEn = [
  '', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', //
  'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
];
const _tensEn = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];

String _englishBelow1000(int n) {
  final h = n ~/ 100, r = n % 100;
  final rest = r < 20 ? _onesEn[r] : '${_tensEn[r ~/ 10]}${r % 10 == 0 ? '' : '-${_onesEn[r % 10]}'}';
  return [if (h > 0) '${_onesEn[h]} hundred', if (r > 0) rest].join(' and ');
}

/// English reading of [i] (valid below one million).
String _numWordsEn(int i) {
  if (i == 0) return 'zero';
  final th = i ~/ 1000 % 1000, rest = i % 1000;
  return [if (th > 0) '${_englishBelow1000(th)} thousand', if (rest > 0) _englishBelow1000(rest)].join(rest > 0 && rest < 100 ? ' and ' : ' ');
}

const _ones = [
  '',
  'واحد',
  'اثنان',
  'ثلاثة',
  'أربعة',
  'خمسة',
  'ستة',
  'سبعة',
  'ثمانية',
  'تسعة',
  'عشرة'
];
const _teens = [
  'عشرة', 'أحد عشر', 'اثنا عشر', 'ثلاثة عشر', 'أربعة عشر', //
  'خمسة عشر', 'ستة عشر', 'سبعة عشر', 'ثمانية عشر', 'تسعة عشر',
];
const _tens = ['', '', 'عشرون', 'ثلاثون', 'أربعون', 'خمسون', 'ستون', 'سبعون', 'ثمانون', 'تسعون'];
const _hunds = [
  '',
  'مئة',
  'مئتان',
  'ثلاثمئة',
  'أربعمئة',
  'خمسمئة',
  'ستمئة',
  'سبعمئة',
  'ثمانمئة',
  'تسعمئة'
];

String _below1000(int n) {
  final parts = <String>[];
  final h = n ~/ 100, r = n % 100;
  if (h > 0) parts.add(_hunds[h]);
  if (r > 0) {
    if (r < 10) {
      parts.add(_ones[r]);
    } else if (r < 20) {
      parts.add(_teens[r - 10]);
    } else {
      final t = r ~/ 10, o = r % 10;
      parts.add(o > 0 ? '${_ones[o]} و${_tens[t]}' : _tens[t]);
    }
  }
  return parts.join(' و');
}

/// Arabic reading of the integer part of [n] (valid below one million).
String numWords(num n) {
  if (NumMask.on) return NumMask.text;
  final i = n.floor();
  if (Terms.english) return _numWordsEn(i);
  if (i == 0) return 'صفر';
  final th = i ~/ 1000, rest = i % 1000;
  final parts = <String>[];
  if (th > 0) {
    if (th == 1) {
      parts.add('ألف');
    } else if (th == 2) {
      parts.add('ألفان');
    } else if (th <= 10) {
      parts.add('${_below1000(th)} آلاف');
    } else {
      final m = th % 1000;
      parts.add('${_below1000(m != 0 ? m : th)} ألف');
    }
  }
  if (rest > 0) parts.add(_below1000(rest));
  return parts.join(' و');
}

/// Arabic reading of a weight in grams, e.g. 4.31 →
/// «أربعة غرامات وواحد وثلاثون سانتي». Rounds to centi-grams like the JS
/// original (`Math.round(g*100)`).
String weightWords(num? g) {
  if (NumMask.on) return NumMask.text;
  final v = (g == null || g.isNaN) ? 0.0 : g.toDouble();
  final c = jsRound(v * 100).toInt();
  final gi = c ~/ 100, ce = c % 100;
  if (Terms.english) {
    final parts = [
      if (gi > 0) '${_numWordsEn(gi)} ${gi == 1 ? 'gram' : 'grams'}',
      if (ce > 0) '${_numWordsEn(ce * 10)} milligrams',
    ];
    final t = c == 0 ? 'zero' : parts.join(' and ');
    return '${t[0].toUpperCase()}${t.substring(1)}';
  }
  if (c == 0) return 'صفر';
  final out = <String>[];
  if (gi > 0) {
    String s;
    if (gi == 1) {
      s = tx('غرام واحد', 'جرام واحد');
    } else if (gi == 2) {
      s = tx('غرامان', 'جرامان');
    } else if (gi <= 10) {
      s = '${numWords(gi)} ${tx('غرامات', 'جرامات')}';
    } else if (gi % 100 == 0) {
      s = '${numWords(gi)} ${tx('غرام', 'جرام')}';
    } else {
      s = '${numWords(gi)} ${tx('غراماً', 'جراماً')}';
    }
    out.add(s);
  }
  if (ce > 0) {
    out.add(Terms.saudi
        ? _milligrams(ce * 10)
        : ce == 1
            ? 'سانتي واحد'
            : ce == 2
                ? 'سانتيان'
                : '${numWords(ce)} سانتي');
  }
  return out.join(' و');
}

/// 10..990 milligrams (one «سانتي» = 10 milligrams): «ثلاثمئة وعشرة مليغرامات».
String _milligrams(int mg) {
  final r = mg % 100;
  final unit = r == 0
      ? 'مليغرام'
      : r <= 10
          ? 'مليغرامات'
          : 'مليغراماً';
  return '${mg == 200 ? 'مئتا' : numWords(mg)} $unit';
}

/// Arabic day name of an ISO `yyyy-mm-dd` date.
String dayNameAr(String isoDate) {
  final p = isoDate.split('-').map(int.parse).toList();
  return daysAr[DateTime(p[0], p[1], p[2]).weekday % 7];
}
