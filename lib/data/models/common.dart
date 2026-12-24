import 'dart:math';

import 'package:gold_core/gold_core.dart' show tx;

/// Client-side UUID v4 (rows are created offline, so ids are made here).
String newId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// ISO date `yyyy-mm-dd` of [d] (local calendar day).
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Inclusive range of ISO dates (`yyyy-mm-dd`). Null bound = open.
class DateRange {
  const DateRange({this.from, this.to});

  /// One day.
  const DateRange.day(String day) : from = day, to = day;

  /// A month `yyyy-mm`.
  factory DateRange.month(String ym) => DateRange(from: '$ym-01', to: '$ym-31');

  final String? from;
  final String? to;

  bool contains(String isoDay) =>
      (from == null || isoDay.compareTo(from!) >= 0) && (to == null || isoDay.compareTo(to!) <= 0);

  @override
  bool operator ==(Object other) => other is DateRange && other.from == from && other.to == to;
  @override
  int get hashCode => Object.hash(from, to);
  @override
  String toString() => 'DateRange($from..$to)';
}

/// Time source: the fake backend pins "today" to the demo day.
abstract interface class AppClock {
  DateTime now();
}

class SystemClock implements AppClock {
  const SystemClock();
  @override
  DateTime now() => DateTime.now();
}

/// Fixed day, real time of day (demo / tests).
class FixedDayClock implements AppClock {
  const FixedDayClock(this.day);
  final DateTime day;
  @override
  DateTime now() {
    final n = DateTime.now();
    return DateTime(day.year, day.month, day.day, n.hour, n.minute, n.second);
  }
}

extension AppClockX on AppClock {
  String today() => isoDate(now());
}

double? numOrNull(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse('$v'));
double numOr0(Object? v) => numOrNull(v) ?? 0;
DateTime? dtOrNull(Object? v) => v == null ? null : DateTime.tryParse('$v');

/// Thrown by repositories; [messageAr] is shown to the user.
class DataException implements Exception {
  const DataException(this.code, this._message, [this._saudi]);

  /// e.g. `permission`, `not_found`, `validation`, `conflict`.
  final String code;
  final String _message;

  /// Saudi wording of a constant message (`Terms.saudi`).
  final String? _saudi;
  String get messageAr => tx(_message, _saudi ?? _message);

  static const permission = DataException('permission', 'ليست لديك صلاحية لهذه العملية', 'ليست لديك صلاحية لهذه العملية');
  static const notFound = DataException('not_found', 'العنصر غير موجود', 'العنصر غير موجود');

  @override
  String toString() => 'DataException($code: $messageAr)';
}
