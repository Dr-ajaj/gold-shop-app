/// «راسل الدعم» (2026-12-10): one thread per shop between its owner and the
/// developer (who answers from «قاعدة البيانات»). Online only.
library;

import '../models/common.dart';

class SupportMessage {
  const SupportMessage({required this.id, required this.body, required this.fromDeveloper, required this.at, this.readAt});
  final String id;
  final String body;
  final bool fromDeveloper;
  final DateTime at;
  final DateTime? readAt;

  factory SupportMessage.fromJson(Map<String, Object?> j) => SupportMessage(
        id: '${j['id']}',
        body: '${j['body'] ?? ''}',
        fromDeveloper: j['from_developer'] == true,
        at: DateTime.tryParse('${j['created_at']}')?.toLocal() ?? DateTime.now(),
        readAt: DateTime.tryParse('${j['read_at'] ?? ''}')?.toLocal(),
      );
}

/// Longest message the server takes.
const supportMaxLength = 2000;

/// Owner only; throws [DataException] on failure.
abstract interface class SupportChatService {
  /// Oldest first. Marks the developer's answers as read.
  Future<List<SupportMessage>> thread();
  Future<void> send(String body);
}
