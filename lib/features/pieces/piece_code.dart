/// Pure logic of «باركود القطعة»: cleaning a code as read, finding its piece
/// in «المعروضات», reading the details a tag itself carries, and telling a
/// USB / Bluetooth reader (it types like a keyboard) from a person typing.
library;

import 'dart:convert';

import 'package:gold_shop_app/data/contracts.dart';

/// Longest code kept; the server checks the same (v163).
const maxCodeLength = 512;

/// The code as saved and compared: no scanner prefix (AIM id such as `]C1`),
/// no control characters at the ends, Latin digits. '' = nothing readable.
String cleanCode(String raw) {
  var s = normDigits(raw).replaceFirst(RegExp(r'^[\s\x00-\x1f]*\][A-Za-z][0-9A-Za-z]'), '');
  s = s.replaceAll(RegExp(r'^[\s\x00-\x1f]+|[\s\x00-\x1f]+$'), '');
  return s.length > maxCodeLength ? '' : s;
}

/// What a code leads to.
sealed class CodeResult {
  const CodeResult();
}

/// Exactly one piece on display carries it.
class CodeFound extends CodeResult {
  const CodeFound(this.piece);
  final ShopPiece piece;
}

/// A model code shared by several pieces: the person picks one.
class CodeSeveral extends CodeResult {
  const CodeSeveral(this.pieces);
  final List<ShopPiece> pieces;
}

/// Not on display. [data] holds what the tag itself says (null = only a
/// number). A bare number is never guessed at: 001240 may be a serial.
class CodeUnknown extends CodeResult {
  const CodeUnknown(this.code, this.data);
  final String code;
  final TagData? data;
}

/// Finds [raw] among [available]. The tag's own code comes first, then the
/// shop's piece number (المعروضات «رقم»), so a supplier's 1003 never opens
/// piece number 1003 when another piece is saved with that code.
CodeResult findByCode(String raw, List<ShopPiece> available) {
  final code = cleanCode(raw);
  if (code.isEmpty) return const CodeUnknown('', null);
  final key = code.toUpperCase();
  final same = [
    for (final p in available)
      if (p.barcode != null && p.barcode!.toUpperCase() == key) p,
  ];
  if (same.length == 1) return CodeFound(same.single);
  if (same.length > 1) return CodeSeveral(same);
  if (RegExp(r'^\d{1,9}$').hasMatch(code)) {
    final n = int.parse(code);
    for (final p in available) {
      if (p.number == n) return CodeFound(p);
    }
  }
  return CodeUnknown(code, readTagData(raw));
}

/// Details written inside the code itself.
class TagData {
  const TagData({this.name, this.karat, this.weight});
  final String? name;
  final int? karat;

  /// Grams, net when the tag tells net from gross.
  final double? weight;
}

const _karats = {14, 18, 21, 22, 24};

/// Karat from «21», «21K» or the fineness 585 / 750 / 875 / 916 / 999.
int? readKarat(String s) {
  final m = RegExp(r'^\s*(\d{2,3}(?:\.\d+)?)\s*(?:k|kt|ct|karat|carat|قيراط)?\s*$', caseSensitive: false).firstMatch(normDigits(s));
  final n = m == null ? null : double.parse(m.group(1)!);
  if (n == null) return null;
  if (_karats.contains(n)) return n.toInt();
  return switch (n.floor()) {
    585 => 14,
    750 => 18,
    875 => 21,
    916 || 917 => 22,
    995 || 999 => 24,
    _ => null,
  };
}

/// Grams from «12.4», «12,40 g», «12.4 جم». Null for another unit.
double? readGrams(String s) {
  final m = RegExp(r'^\s*(\d{1,4}(?:[.,٫]\d{1,3})?)\s*(?:g|gm|gms|gr|gram|grams|جم|غ|غم|غرام|جرام)?\s*\.?\s*$', caseSensitive: false).firstMatch(normDigits(s));
  final n = m == null ? null : double.tryParse(m.group(1)!.replaceAll(RegExp('[,٫]'), '.'));
  return n == null || n <= 0 || n >= 5000 ? null : n;
}

const _nameKeys = {'name', 'item', 'description', 'desc', 'الاسم', 'اسم', 'الصنف', 'الوصف'};
const _karatKeys = {'karat', 'carat', 'k', 'kt', 'purity', 'fineness', 'العيار', 'عيار', 'القيراط'};
const _netKeys = {'net', 'netweight', 'netwt', 'nw', 'nwt', 'goldweight', 'الوزنالصافي', 'وزنالذهب', 'الصافي'};
const _weightKeys = {'weight', 'wt', 'w', 'الوزن', 'وزن'};

/// The details a tag's QR / Data Matrix carries, only where the tag names
/// them: GS1 net weight, JSON, or «key: value» parts. Null = nothing certain.
/// A gross weight alone is not used: the price needs the gold's own weight.
TagData? readTagData(String raw) {
  final gs1 = _gs1Grams(raw);
  if (gs1 != null) return TagData(weight: gs1);
  final fields = _fields(normDigits(raw).trim());
  String? pick(Set<String> keys) {
    for (final k in keys) {
      final v = fields[k];
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  final karat = pick(_karatKeys), weight = pick(_netKeys) ?? pick(_weightKeys);
  final k = karat == null ? null : readKarat(karat);
  final w = weight == null ? null : readGrams(weight);
  if (k == null && w == null) return null;
  return TagData(name: pick(_nameKeys), karat: k, weight: w);
}

Map<String, String> _fields(String s) {
  String key(Object? k) => '$k'.toLowerCase().replaceAll(RegExp(r'[\s_\-.]'), '');
  if (s.startsWith('{')) {
    try {
      final j = jsonDecode(s);
      if (j is Map) return {for (final e in j.entries) if (e.value is String || e.value is num) key(e.key): '${e.value}'.trim()};
    } on FormatException catch (_) {}
    return const {};
  }
  final url = Uri.tryParse(s);
  if (url != null && url.scheme.startsWith('http')) {
    try {
      return {for (final e in url.queryParameters.entries) key(e.key): e.value.trim()};
    } on FormatException catch (_) {
      return const {}; // broken % escapes
    }
  }
  final out = <String, String>{};
  for (final part in s.split(RegExp(r'[\n\r;؛|،]|,\s+'))) {
    final m = RegExp(r'^([^:=]{1,24})[:=](.+)$').firstMatch(part.trim());
    if (m != null) out.putIfAbsent(key(m.group(1)), () => m.group(2)!.trim());
  }
  return out;
}

/// Fixed-length GS1 fields that may stand before the weight on a tag.
const _gs1Fixed = {'00': 18, '01': 14, '02': 14, '11': 6, '13': 6, '15': 6, '17': 6, '20': 2};
const _gs1Variable = {'10', '21', '22', '240', '241', '250'};

/// Net weight (AI 310n, kilograms) of a GS1 code, in grams. Only for codes
/// that say they are GS1: an AIM id, a leading FNC1, or «(01)…» text.
double? _gs1Grams(String raw) {
  var s = raw.trimLeft();
  if (RegExp(r'^\(\d{2,4}\)').hasMatch(s)) {
    final m = RegExp(r'\(310([0-5])\)(\d{6})(?!\d)').firstMatch(s);
    return m == null ? null : _kgToGrams(m.group(2)!, int.parse(m.group(1)!));
  }
  final id = RegExp(r'^(?:\](?:C1|d2|Q3|e0)|\x1d)').firstMatch(raw);
  if (id == null) return null;
  s = raw.substring(id.end);
  while (s.isNotEmpty) {
    if (s.startsWith('\x1d')) {
      s = s.substring(1);
      continue;
    }
    final w = RegExp(r'^310([0-5])(\d{6})').firstMatch(s);
    if (w != null) return _kgToGrams(w.group(2)!, int.parse(w.group(1)!));
    final fixed = s.length < 2 ? null : _gs1Fixed[s.substring(0, 2)];
    if (fixed != null && s.length >= 2 + fixed) {
      s = s.substring(2 + fixed);
      continue;
    }
    if (!_gs1Variable.any(s.startsWith)) return null; // unknown field: stop
    final end = s.indexOf('\x1d');
    if (end < 0) return null;
    s = s.substring(end + 1);
  }
  return null;
}

double? _kgToGrams(String digits, int decimals) {
  var div = 1;
  for (var i = 0; i < decimals; i++) {
    div *= 10;
  }
  final g = int.parse(digits) * 1000 / div;
  return g <= 0 || g >= 5000 ? null : g;
}

/// Tells a reader from a person: a reader types the whole code within
/// milliseconds and ends it with Enter (or Tab). Feed it every key; it
/// returns the code when one is complete.
///
/// Give it the character of the PHYSICAL key (US layout), so a code still
/// reads right while Windows is on the Arabic keyboard.
class ReaderKeys {
  ReaderKeys({this.maxGap = const Duration(milliseconds: 60), this.minLength = 3});
  final Duration maxGap;
  final int minLength;

  final _buf = StringBuffer();
  Duration? _last;

  void _start() {
    _buf.clear();
    _last = null;
  }

  /// A printable key pressed at [at] (any steady clock).
  void char(String c, Duration at) {
    if (_last != null && at - _last! > maxGap) _start();
    _buf.write(c);
    _last = at;
  }

  /// Enter / Tab at [at]: the code, or null when it was typed by hand.
  String? end(Duration at) {
    final s = _buf.toString();
    final fast = _last != null && at - _last! <= maxGap;
    _start();
    return fast && s.length >= minLength ? s : null;
  }
}
