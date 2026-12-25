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

/// How long a deleted record can be brought back.
const restoreWindow = Duration(days: 3);

/// Delete lines that get «إرجاع»: the latest deletion of a record that has not
/// been brought back, for three days.
Set<String> restorableEntries(Iterable<ActivityEntry> all, DateTime now) {
  const kinds = {'sales', 'purchases', 'expenses', 'customers', 'customer_debts', 'debt_payments', 'cash_closes'};
  final seen = <String>{};
  final out = <String>{};
  for (final e in filterActivity(all)) {
    final id = e.entityId;
    if (id == null || !kinds.contains(e.entity)) continue;
    final change = (e.details['changed'] as Map?)?['deleted_at'] as Map?;
    final back = change != null && change['new'] == null;
    if (e.action != ActivityAction.delete && !back) continue;
    if (!seen.add(id) || back) continue;
    // `old`: the row was really removed, there is nothing to bring back.
    if (!e.details.containsKey('old') && now.difference(e.at) < restoreWindow) out.add(e.id);
  }
  return out;
}
