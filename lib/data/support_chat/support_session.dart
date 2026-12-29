/// «الدعم الفني» as a session (v201, 2026-12-29): the user asks for a chat,
/// the developer accepts it in «قاعدة البيانات», they talk, and when he ends
/// it the conversation is deleted on both sides. A request nobody accepts
/// within [SupportSession.waitMinutes] minutes ends as «الدعم غير متاح الآن».
library;

enum SupportSessionStatus {
  /// Nothing asked: «تواصل مع الدعم الفني» with «اطلب محادثة».
  none,

  /// Waiting for the developer.
  pending,

  /// The chat is open.
  active,

  /// The developer ended it: «انتهت الجلسة، شكراً لك».
  ended,

  /// Nobody accepted in time (or he declined): «الدعم غير متاح الآن».
  unavailable,
}

class SupportSession {
  const SupportSession({this.on = true, this.status = SupportSessionStatus.none, this.id, this.subject, this.requestedAt, this.acceptedAt, this.waitMinutes = 30});

  /// This server has no sessions: the open thread as before v201.
  static const off = SupportSession(on: false);

  final bool on;
  final SupportSessionStatus status;
  final String? id, subject;
  final DateTime? requestedAt, acceptedAt;
  final int waitMinutes;

  factory SupportSession.fromJson(Map<String, Object?> j) => SupportSession(
        on: j['on'] != false,
        status: switch (j['status']) {
          'pending' => SupportSessionStatus.pending,
          'active' => SupportSessionStatus.active,
          'ended' => SupportSessionStatus.ended,
          'expired' => SupportSessionStatus.unavailable,
          _ => SupportSessionStatus.none,
        },
        id: j['id'] as String?,
        subject: j['subject'] as String?,
        requestedAt: DateTime.tryParse('${j['requested_at'] ?? ''}')?.toLocal(),
        acceptedAt: DateTime.tryParse('${j['accepted_at'] ?? ''}')?.toLocal(),
        waitMinutes: (j['wait_minutes'] as num? ?? 30).toInt(),
      );
}

/// Longest subject the server keeps.
const supportSubjectMaxLength = 120;

/// The caller's own session (the owner's, or an employee's). Throws
/// [DataException] on failure.
abstract interface class SupportSessionService {
  Future<SupportSession> state();

  /// Asks for a chat; the same request again while one waits.
  Future<SupportSession> request(String subject);

  /// Takes back a waiting request.
  Future<SupportSession> cancel();

  /// «تم» on the end screen: back to the first one.
  Future<SupportSession> seen();
}
