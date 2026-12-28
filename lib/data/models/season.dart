import 'package:gold_core/gold_core.dart' show tr;

import 'common.dart' show isoDate;
import 'settings.dart' show ShopSettings;

/// The seasons of a Saudi gold shop.
enum Season {
  ramadan('رمضان'),
  fitr('عيد الفطر'),
  adha('عيد الأضحى');

  const Season(this._label);
  final String _label;
  String get label => tr(_label);
}

/// First days of Ramadan, Shawwal and Dhu al-Hijjah in the Umm al-Qura calendar.
const _starts = [
  ['2024-03-11', '2024-04-10', '2024-06-07'], ['2025-03-01', '2025-03-30', '2025-05-28'], ['2026-02-18', '2026-03-20', '2026-05-18'], //
  ['2027-02-08', '2027-03-09', '2027-05-07'], ['2028-01-28', '2028-02-26', '2028-04-26'], ['2029-01-16', '2029-02-14', '2029-04-15'],
  ['2030-01-05', '2030-02-04', '2030-04-04'], ['2030-12-26', '2031-01-24', '2031-03-24'], ['2031-12-16', '2032-01-14', '2032-03-13'],
  ['2032-12-04', '2033-01-03', '2033-03-03'], ['2033-11-23', '2033-12-23', '2034-02-20'], ['2034-11-12', '2034-12-12', '2035-02-10'],
  ['2035-11-01', '2035-12-01', '2036-01-30'], ['2036-10-21', '2036-11-19', '2037-01-18'], ['2037-10-10', '2037-11-09', '2038-01-07'],
  ['2038-09-30', '2038-10-29', '2038-12-27'], ['2039-09-19', '2039-10-19', '2039-12-17'], ['2040-09-08', '2040-10-07', '2040-12-06'],
];

DateTime _day(String s) => DateTime.parse('${s}T00:00:00Z');
String _iso(DateTime d) => isoDate(d);

/// One season, both days included (`yyyy-mm-dd`).
class SeasonDays {
  const SeasonDays(this.from, this.to);
  final String from, to;
  bool has(String date) => date.compareTo(from) >= 0 && date.compareTo(to) <= 0;
  int get length => _day(to).difference(_day(from)).inDays + 1;
}

/// Every known turn of [s]. The month of Ramadan; the first ten days of
/// Shawwal; Dhu al-Hijjah up to the last day of the feast (13th).
List<SeasonDays> seasonDays(Season s) => [
  for (final y in _starts)
    switch (s) {
      Season.ramadan => SeasonDays(y[0], _iso(_day(y[1]).subtract(const Duration(days: 1)))),
      Season.fitr => SeasonDays(y[1], _iso(_day(y[1]).add(const Duration(days: 9)))),
      Season.adha => SeasonDays(y[2], _iso(_day(y[2]).add(const Duration(days: 12)))),
    },
];

/// The turn running on [today] or the next one, and the last finished one.
({SeasonDays? next, SeasonDays? last}) seasonTurns(Season s, String today) {
  final all = seasonDays(s);
  return (next: all.where((d) => d.to.compareTo(today) >= 0).firstOrNull, last: all.where((d) => d.to.compareTo(today) < 0).lastOrNull);
}

/// The season whose next turn comes first.
Season nearestSeason(String today) => Season.values.reduce((a, b) => (seasonTurns(b, today).next?.from ?? '9').compareTo(seasonTurns(a, today).next?.from ?? '9') < 0 ? b : a);

int daysUntil(String date, String today) => _day(date).difference(_day(today)).inDays;

/// A season the shop adds itself in «مبيعات المواسم» (a name and its days,
/// both included). Kept in the shop's settings (`custom_seasons`), no table.
class CustomSeason {
  const CustomSeason({required this.id, required this.name, required this.from, required this.to});
  final String id, name;

  /// `yyyy-mm-dd`.
  final String from, to;

  SeasonDays get days => SeasonDays(from, to);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'from': from, 'to': to};
  static CustomSeason? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'], from = j['from'], to = j['to'];
    if (id is! String || name is! String || from is! String || to is! String || from.length != 10 || to.length != 10) return null;
    return CustomSeason(id: id, name: name, from: from, to: to);
  }
}

extension CustomSeasonsX on ShopSettings {
  /// Oldest first, as added.
  List<CustomSeason> get customSeasons => [
    for (final j in (extra['custom_seasons'] is List ? extra['custom_seasons'] as List : const [])) ?CustomSeason.fromJson(j),
  ];
  ShopSettings withCustomSeasons(List<CustomSeason> list) => copyWith(extra: {...extra, 'custom_seasons': [for (final s in list) s.toJson()]});
}
