/// «اطلب الموافقة من الدعم» (shop server v202, 2026-12-30): a device waiting
/// on «جهاز جديد بانتظار الموافقة» asks the developer to look at it. No chat:
/// an optional one-line note goes with the e-mail, the time, the shop and the
/// device. One send per [deviceHelpGap] and [deviceHelpPerDay] a day (the
/// server's rule). Owners still cannot approve devices.
library;

import '../models/common.dart';

/// Longest note the server keeps.
const deviceHelpNoteMax = 80;

/// Time between two sends.
const deviceHelpGap = Duration(minutes: 5);

/// Sends per device per 24 hours.
const deviceHelpPerDay = 3;

/// Where this device stands with its requests.
class DeviceHelp {
  const DeviceHelp({this.device = true, this.lastAt, this.wait = Duration.zero, this.leftToday = deviceHelpPerDay, this.status, this.readAt});

  /// False: this session has no device id (nothing can be sent).
  final bool device;

  /// The last send in the last 24 hours; null = none.
  final DateTime? lastAt;

  /// How long until the next send is allowed (zero = now).
  final Duration wait;
  final int leftToday;

  /// The last request: `open`, `approved` or `refused`.
  final String? status;

  /// When [wait] was read; the countdown runs from here.
  final DateTime? readAt;

  bool get sent => lastAt != null;

  /// Time left at [now].
  Duration waitAt(DateTime now) {
    final left = wait - now.difference(readAt ?? now);
    return left.isNegative ? Duration.zero : left;
  }

  bool canSendAt(DateTime now) => device && leftToday > 0 && waitAt(now) == Duration.zero;

  factory DeviceHelp.fromJson(Map<String, Object?> j, {DateTime? now}) => DeviceHelp(
        device: j['device'] != false,
        lastAt: DateTime.tryParse('${j['last_at'] ?? ''}')?.toLocal(),
        wait: Duration(seconds: (j['wait_seconds'] as num? ?? 0).toInt()),
        leftToday: (j['left_today'] as num? ?? deviceHelpPerDay).toInt(),
        status: j['status'] as String?,
        readAt: now ?? DateTime.now(),
      );
}

/// «m:ss» of a countdown.
String deviceHelpClock(Duration d) => '${d.inMinutes}:${'${d.inSeconds % 60}'.padLeft(2, '0')}';

/// The caller's own device in this session. Throws [DataException].
abstract interface class DeviceHelpService {
  Future<DeviceHelp> state();

  /// Sends the request with an optional [note] (cut to [deviceHelpNoteMax]).
  Future<DeviceHelp> request(String note);
}

/// The server's refusals, in Arabic.
DataException deviceHelpError(String? hint) => switch (hint) {
      'wait' => const DataException('wait', 'أُرسل طلبك، ويمكنك إعادة الإرسال بعد انتهاء العدّ'),
      'too_many' => const DataException('rate', 'وصلت إلى حد الطلبات لهذا اليوم. سيُراجع طلبك، واضغط «تحديث» بعد الموافقة.'),
      'not_pending' => const DataException('state', 'هذا الجهاز لا ينتظر الموافقة الآن. اضغط «تحديث».'),
      'no_device' => const DataException('state', 'تعذّر التعرّف على هذا الجهاز. اضغط «تحديث» ثم حاول مرة أخرى.'),
      _ => const DataException('server', 'تعذّر إرسال الطلب، حاول بعد قليل'),
    };

/// The demo: the same rules on the device.
class FakeDeviceHelp implements DeviceHelpService {
  FakeDeviceHelp({DateTime Function()? clock}) : _now = clock ?? DateTime.now;
  final DateTime Function() _now;
  final sends = <({DateTime at, String? note})>[];

  @override
  Future<DeviceHelp> state() async {
    final now = _now();
    final day = sends.where((s) => now.difference(s.at) < const Duration(hours: 24)).toList();
    final left = deviceHelpPerDay - day.length;
    final next = day.isEmpty ? null : (left <= 0 ? day.first.at.add(const Duration(hours: 24)) : day.last.at.add(deviceHelpGap));
    final wait = next == null || !next.isAfter(now) ? Duration.zero : next.difference(now);
    return DeviceHelp(lastAt: day.lastOrNull?.at, wait: wait, leftToday: left < 0 ? 0 : left, status: day.isEmpty ? null : 'open', readAt: now);
  }

  @override
  Future<DeviceHelp> request(String note) async {
    final s = await state();
    if (s.leftToday == 0) throw deviceHelpError('too_many');
    if (s.wait > Duration.zero) throw deviceHelpError('wait');
    final t = note.trim().replaceAll(RegExp(r'\s+'), ' ');
    sends.add((at: _now(), note: t.isEmpty ? null : (t.length > deviceHelpNoteMax ? t.substring(0, deviceHelpNoteMax) : t)));
    return state();
  }
}
