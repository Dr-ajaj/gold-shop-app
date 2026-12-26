import 'package:gold_core/gold_core.dart' show tr, dayUnit;

/// Length of the sideloaded (free) build's signature.
const freePeriod = Duration(days: 7);

/// Time left until the free build stops opening.
class FreeLeft {
  const FreeLeft(this.remaining);
  final Duration remaining;

  bool get expired => remaining <= Duration.zero;

  /// Whole days shown to the user (rounded up, like the prototype).
  int get days => expired ? 0 : (remaining.inMilliseconds / Duration.millisecondsPerDay).ceil();

  int get unitDays => remaining.inDays;
  int get unitHours => remaining.inHours % 24;
  int get unitMinutes => remaining.inMinutes % 60;
  int get unitSeconds => remaining.inSeconds % 60;

  /// Share of the 7 days left, 0..1.
  double get fraction => (remaining.inMilliseconds / freePeriod.inMilliseconds).clamp(0.0, 1.0);

  /// Red badge when two days or fewer are left.
  bool get low => days <= 2;

  /// `باقي 5 أيام` / `باقي يوم` / `باقي 2 يوم`.
  String get label => tr('باقي {0} {1}', [days, dayUnit(days)]);
}

FreeLeft freeLeft(DateTime expiry, DateTime now) {
  final d = expiry.difference(now);
  return FreeLeft(d.isNegative ? Duration.zero : d);
}
