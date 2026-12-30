/// The real microphone of «مراسلة الدعم».
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models/common.dart';
import 'support_chat.dart';
import 'temp_file_web.dart' if (dart.library.io) 'temp_file_io.dart';

class MicRecorder implements VoiceRecorder {
  AudioRecorder? _rec;
  final _watch = Stopwatch();
  final _heard = <double>[];
  StreamSubscription<Amplitude>? _listen;
  final _levels = StreamController<double>.broadcast();

  @override
  Stream<double> get levels => _levels.stream;

  @override
  Future<void> start() async {
    final rec = _rec ??= AudioRecorder();
    if (!await rec.hasPermission()) {
      throw const DataException('mic', 'اسمح للتطبيق باستخدام الميكروفون من الإعدادات');
    }
    // AAC plays everywhere; some browsers only record Opus.
    final encoder = await rec.isEncoderSupported(AudioEncoder.aacLc) ? AudioEncoder.aacLc : AudioEncoder.opus;
    final path = kIsWeb ? '' : '${(await getTemporaryDirectory()).path}/support_voice.${encoder == AudioEncoder.aacLc ? 'm4a' : 'ogg'}';
    await rec.start(RecordConfig(encoder: encoder, bitRate: 32000, numChannels: 1), path: path);
    _watch
      ..reset()
      ..start();
    _heard.clear();
    _listen = rec.onAmplitudeChanged(const Duration(milliseconds: 90)).listen((a) {
      final v = loudness(a.current);
      _heard.add(v);
      _levels.add(v);
    }, onError: (_) {});
  }

  @override
  Future<SupportMedia> stop() async {
    await _listen?.cancel();
    final path = await _rec?.stop();
    _watch.stop();
    if (path == null) throw const DataException('mic', 'تعذّر التسجيل، حاول مرة أخرى');
    final bytes = await XFile(path).readAsBytes();
    await deleteTemp(path); // nothing of a conversation stays behind
    final length = _watch.elapsed < const Duration(seconds: 1) ? const Duration(seconds: 1) : _watch.elapsed;
    return SupportMedia.voice(bytes, length, wave: waveOf(_heard));
  }

  @override
  Future<void> cancel() async {
    await _listen?.cancel();
    await _rec?.cancel();
    _watch.stop();
  }
}

/// A microphone level in dBFS as 0..1: a quiet room is about -50, speech near
/// the phone -30 to -8.
double loudness(double db) => db.isFinite ? ((db + 48) / 40).clamp(0.0, 1.0) : 0;

/// What a recording's first bytes say it is (the players need it on the web).
String voiceMime(Uint8List b) {
  if (b.length > 4 && b[0] == 0x1A && b[1] == 0x45) return 'audio/webm';
  if (b.length > 4 && b[0] == 0x4F && b[1] == 0x67) return 'audio/ogg';
  return 'audio/mp4';
}
