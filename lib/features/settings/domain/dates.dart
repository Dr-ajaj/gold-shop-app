import 'package:gold_core/gold_core.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// `yyyy-MM-dd`.
String ymdOf(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

/// `yyyy-MM`.
String ymOf(DateTime d) => '${d.year}-${_two(d.month)}';

/// `HH:mm`.
String hmOf(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// Moves a `yyyy-MM` by [delta] months.
String ymShift(String ym, int delta) {
  final p = ym.split('-').map(int.parse).toList();
  final d = DateTime(p[0], p[1] + delta);
  return ymOf(d);
}

/// `تشرين الثاني 2026`.
String monthLabel(String ym) {
  final p = ym.split('-').map(int.parse).toList();
  return '${monthsAr[p[1] - 1]} ${p[0]}';
}

DateTime parseYmd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}
