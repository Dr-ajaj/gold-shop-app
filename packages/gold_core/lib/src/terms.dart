/// Wording of the app. Every shop keeps its own words; the Saudi copy (today
/// only «حساب العرض») shows formal Arabic with the terms of the Saudi gold
/// market instead (عميل، جرام، مليغرام، يناير…). REFERENCE §37.
///
/// The Saudi copy can also be shown in English: the Arabic text in the code is
/// the key, and [Terms.dictionary] gives its English.
library;

import 'dart:async';

abstract final class Terms {
  /// True while the Saudi wording is on. Off = every shop's texts, untouched.
  static bool saudi = false;

  /// English chosen on this device (Saudi copy only).
  static bool englishChosen = false;

  /// Arabic text of the code → English, `{0}`, `{1}`… for the values.
  static Map<String, String> dictionary = const {};

  static final _arabicOnly = Object();

  /// The texts are shown in English right now.
  static bool get english => englishChosen && saudi && Zone.current[_arabicOnly] != true;

  /// Runs [f] (and what it awaits) with Arabic texts whatever the device's
  /// language: invoices, statements, reports and backups.
  static T inArabic<T>(T Function() f) => runZoned(f, zoneValues: {_arabicOnly: true});
}

/// [shop] as always, or [saudi] while the Saudi wording is on. Read it when a
/// widget builds, never from a `static final` / top-level `final`.
String tx(String shop, String saudi) => Terms.saudi ? tr(saudi) : shop;

/// The Arabic text [ar] in the app's language, with `{0}`, `{1}`… replaced by
/// [args]. A text without an English yet stays Arabic. In the English,
/// `{0|sale|sales}` is the number with the word that fits it.
String tr(String ar, [List<Object?> args = const []]) {
  final text = Terms.english ? Terms.dictionary[ar] ?? ar : ar;
  if (args.isEmpty) return text;
  return text.replaceAllMapped(_slot, (m) {
    final i = int.parse(m[1]!);
    if (i >= args.length) return m[0]!;
    return m[2] == null ? '${args[i]}' : '${args[i]} ${'${args[i]}' == '1' ? m[2] : m[3]}';
  });
}

final _slot = RegExp(r'\{(\d+)(?:\|([^|}]*)\|([^|}]*))?\}');
