/// «راسل الدعم» (2026-12-10): one thread per shop between its owner and the
/// developer (who answers from «قاعدة البيانات»). Online only.
library;

import 'dart:typed_data';

import '../models/common.dart';

enum SupportMediaKind { image, voice }

/// A picture or a voice recording sent with «راسل الدعم». No length limit on
/// a recording (the owner's choice, 2026-12-26).
class SupportMedia {
  const SupportMedia.image(this.bytes) : kind = SupportMediaKind.image, length = Duration.zero;
  const SupportMedia.voice(this.bytes, this.length) : kind = SupportMediaKind.voice;
  final SupportMediaKind kind;
  final Uint8List bytes;
  final Duration length;
}

/// The microphone, as a wire: the demo has a stand-in, the real one comes with
/// the server stage.
abstract interface class VoiceRecorder {
  Future<void> start();

  /// The recording so far; ends it.
  Future<SupportMedia> stop();
  Future<void> cancel();
}

class SupportMessage {
  const SupportMessage({required this.id, required this.body, required this.fromDeveloper, required this.at, this.readAt, this.media});
  final SupportMedia? media;
  final String id;
  final String body;
  final bool fromDeveloper;
  final DateTime at;
  final DateTime? readAt;

  /// What the server writes for a message with no words (v178).
  static const _noWords = {'رسالة صوتية', 'صورة'};

  factory SupportMessage.fromJson(Map<String, Object?> j, {SupportMedia? media}) => SupportMessage(
        id: '${j['id']}',
        media: media,
        body: media != null && _noWords.contains(j['body']) ? '' : '${j['body'] ?? ''}',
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
  Future<void> send(String body, {SupportMedia? media});

  /// Null = this server takes text only (no picture / voice buttons).
  VoiceRecorder? get recorder;
}
