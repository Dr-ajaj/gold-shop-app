/// «راسل الدعم» (2026-12-10): one thread per shop between its owner and the
/// developer (who answers from «قاعدة البيانات»). Online only.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../models/common.dart';

enum SupportMediaKind { image, voice }

/// A picture or a voice recording sent with «راسل الدعم». No length limit on
/// a recording (the owner's choice, 2026-12-26).
class SupportMedia {
  const SupportMedia.image(this.bytes) : kind = SupportMediaKind.image, length = Duration.zero, wave = '';
  const SupportMedia.voice(this.bytes, this.length, {this.wave = ''}) : kind = SupportMediaKind.voice;
  final SupportMediaKind kind;
  final Uint8List bytes;
  final Duration length;

  /// The shape of the sound, one hex digit per bar ([waveOf]); may be empty.
  final String wave;
}

/// Bars of a recording in its bubble.
const waveBars = 32;

/// The loudness heard while recording (0..1), as [SupportMedia.wave].
String waveOf(List<double> levels) {
  if (levels.isEmpty) return '';
  final n = math.min(waveBars, levels.length);
  return [
    for (var i = 0; i < n; i++)
      (levels.sublist(i * levels.length ~/ n, math.max(i * levels.length ~/ n + 1, (i + 1) * levels.length ~/ n)).reduce(math.max).clamp(0, 1) * 15).round().toRadixString(16),
  ].join();
}

/// The microphone, as a wire: the demo has a stand-in.
abstract interface class VoiceRecorder {
  Future<void> start();

  /// How loud it is now (0..1), several times a second while recording.
  Stream<double> get levels;

  /// The recording so far; ends it.
  Future<SupportMedia> stop();
  Future<void> cancel();
}

class SupportMessage {
  const SupportMessage({required this.id, required this.body, required this.fromDeveloper, required this.at, this.readAt, this.media, this.replyTo});
  final SupportMedia? media;
  final String id;
  final String body;
  final bool fromDeveloper;
  final DateTime at;
  final DateTime? readAt;

  /// The message this one answers.
  final String? replyTo;

  /// What the server writes for a message with no words.
  static const _noWords = {'رسالة صوتية', 'صورة'};

  factory SupportMessage.fromJson(Map<String, Object?> j, {SupportMedia? media}) => SupportMessage(
        id: '${j['id']}',
        media: media,
        body: media != null && _noWords.contains(j['body']) ? '' : '${j['body'] ?? ''}',
        fromDeveloper: j['from_developer'] == true,
        at: DateTime.tryParse('${j['created_at']}')?.toLocal() ?? DateTime.now(),
        readAt: DateTime.tryParse('${j['read_at'] ?? ''}')?.toLocal(),
        replyTo: j['reply_to'] as String?,
      );
}

/// Longest message the server takes.
const supportMaxLength = 2000;

/// Owner only; throws [DataException] on failure.
abstract interface class SupportChatService {
  /// Oldest first. Marks the developer's answers as read.
  Future<List<SupportMessage>> thread();
  Future<void> send(String body, {SupportMedia? media, String? replyTo});

  /// This server keeps which message is answered.
  bool get replies;

  /// Null = this server takes text only (no picture / voice buttons).
  VoiceRecorder? get recorder;
}
