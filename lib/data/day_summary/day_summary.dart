/// «رسالة نهاية اليوم» (v184): the owner's own switch and hour. The message
/// itself is written and sent by the shop server.
library;

/// [hour] 0–23, Riyadh time.
typedef DaySummaryPrefs = ({bool enabled, int hour});

abstract interface class DaySummaryService {
  Future<DaySummaryPrefs> read();
  Future<DaySummaryPrefs> save(bool enabled, int hour);
}

/// Demo and tests.
class FakeDaySummary implements DaySummaryService {
  DaySummaryPrefs prefs = (enabled: true, hour: 22);

  @override
  Future<DaySummaryPrefs> read() async => prefs;

  @override
  Future<DaySummaryPrefs> save(bool enabled, int hour) async => prefs = (enabled: enabled, hour: hour);
}
