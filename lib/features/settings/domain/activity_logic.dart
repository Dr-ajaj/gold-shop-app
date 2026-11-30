import 'package:gold_shop_app/data/data.dart';

/// Filters for سجل النشاط: any combination, `null` = all. Newest first.
///
/// [actions] matches any of the given actions (e.g. login + logout together).
List<ActivityEntry> filterActivity(
  Iterable<ActivityEntry> all, {
  Set<ActivityAction>? actions,
  String? who,
  DateTime? day,
}) => [
  for (final e in all)
    if ((actions == null || actions.contains(e.action)) &&
        (who == null || e.who == who) &&
        (day == null || (e.at.year == day.year && e.at.month == day.month && e.at.day == day.day)))
      e,
]..sort((a, b) => b.at.compareTo(a.at));

/// Distinct people in the log (for the person filter).
List<String> activityPeople(Iterable<ActivityEntry> all) => {for (final e in all) e.who}.toList()..sort();
