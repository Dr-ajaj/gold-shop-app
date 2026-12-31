/// «البيع بالصوت» in the Windows app. Windows' own recogniser knows English
/// only, so the sentence is recorded and read by an offline Arabic recogniser
/// (sherpa-onnx with the Whisper «small» model). The program ships next to the
/// app; the language file is downloaded once. Nothing said leaves the computer.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'voice_engine.dart';

VoiceEngine? windowsVoiceEngine() => Platform.isWindows ? WindowsVoiceEngine() : null;

typedef VoiceFile = ({String name, int bytes, String sha256});

/// Our own copy on the public site first; the model's home as a second way.
const _sources = [
  'https://github.com/Dr-ajaj/dr-ajaj.github.io/releases/download/voice-ar-v1/',
  'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-small/resolve/main/',
];
const _model = <VoiceFile>[
  (name: 'small-encoder.int8.onnx', bytes: 112442483, sha256: '4cbe7b22fa9026b843b60a68640c747de05bafb1a11b57edc0e66c232d9f33a9'),
  (name: 'small-decoder.int8.onnx', bytes: 262226114, sha256: 'acad50b5c782696e91b55914cc5ab4f756f1532f76e22aa6fc615f39fb69a8ee'),
  (name: 'small-tokens.txt', bytes: 816730, sha256: 'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126'),
];

/// The recogniser's own output: one JSON line holding "text".
String transcriptOf(String output) {
  for (final line in const LineSplitter().convert(output).reversed) {
    final i = line.indexOf('{');
    if (i < 0 || !line.contains('"text"')) continue;
    try {
      final j = jsonDecode(line.substring(i));
      if (j is Map && j['text'] is String) return (j['text'] as String).trim();
    } catch (_) {}
  }
  return '';
}

/// Ends a recording by ear: loudness in dBFS, read every [step]. Done after a
/// pause that follows speech, or when nobody speaks at all.
class SilenceWatch {
  SilenceWatch({this.step = const Duration(milliseconds: 100)});
  final Duration step;
  double _floor = 0;
  Duration _total = Duration.zero;
  Duration _quiet = Duration.zero;
  bool heard = false;

  bool add(double db) {
    _total += step;
    if (db.isFinite && db < _floor) _floor = db < -60 ? -60 : db;
    final speaking = db.isFinite && db > -45 && db > _floor + 12;
    if (speaking) {
      heard = true;
      _quiet = Duration.zero;
    } else {
      _quiet += step;
    }
    if (_total >= const Duration(seconds: 28)) return true;
    return heard ? _quiet >= const Duration(milliseconds: 2500) : _total >= const Duration(seconds: 8);
  }
}

class WindowsVoiceEngine implements ModelVoiceEngine {
  AudioRecorder? _rec;
  StreamSubscription<Amplitude>? _levels;
  SilenceWatch? _watch;
  void Function(String? words)? _done;
  String _language = 'ar';

  @override
  final ValueNotifier<bool> thinking = ValueNotifier(false);

  @override
  int get modelMegabytes => 375;

  String get _program => '${File(Platform.resolvedExecutable).parent.path}\\voice\\sherpa-onnx-offline.exe';

  Future<Directory> _dir() async => Directory('${(await getApplicationSupportDirectory()).path}\\voice-ar').create(recursive: true);

  @override
  Future<bool> get modelReady async => hasVoiceModel(await _dir());

  @override
  final ValueNotifier<double?> progress = ValueNotifier(null);

  /// One engine per app run, one download at a time.
  Future<bool>? _fetching;

  @override
  Future<bool> fetchModel() => _fetching ??= _fetch().whenComplete(() => _fetching = null);

  Future<bool> _fetch() async {
    try {
      progress.value = 0;
      await for (final p in downloadVoiceModelFiles(await _dir())) {
        progress.value = p;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      progress.value = null;
    }
  }

  @override
  Future<void> listen({required String localeId, required void Function(String? words) onDone}) async {
    try {
      if (!await File(_program).exists()) return onDone(null);
      final rec = _rec ??= AudioRecorder();
      if (!await rec.hasPermission()) return onDone(null);
      final dir = await _dir();
      _done = onDone;
      _language = localeId.split('-').first;
      final watch = _watch = SilenceWatch();
      await rec.start(const RecordConfig(encoder: AudioEncoder.wav, sampleRate: 16000, numChannels: 1), path: '${dir.path}\\said.wav');
      _levels = rec.onAmplitudeChanged(watch.step).listen((a) {
        if (watch.add(a.current)) stop();
      }, onError: (_) {});
    } catch (_) {
      _done = null;
      onDone(null);
    }
  }

  @override
  Future<void> stop() async {
    final done = _done;
    _done = null;
    if (done == null) return;
    await _levels?.cancel();
    String? words = '';
    File? said;
    try {
      final path = await _rec?.stop();
      if (path == null) return done(null);
      said = File(path);
      if (_watch?.heard ?? false) {
        thinking.value = true;
        words = await readVoiceFile(_program, await _dir(), language: _language);
      }
    } catch (_) {
      words = null;
    }
    try {
      await said?.delete();
    } catch (_) {}
    thinking.value = false;
    done(words);
  }
}

Future<bool> _has(Directory dir, VoiceFile f) async {
  final file = File('${dir.path}${Platform.pathSeparator}${f.name}');
  return await file.exists() && await file.length() == f.bytes;
}

/// Every language file is there, whole.
Future<bool> hasVoiceModel(Directory dir) async {
  for (final f in _model) {
    if (!await _has(dir, f)) return false;
  }
  return true;
}

/// Downloads what is missing into [dir], checking each file's fingerprint
/// before it counts; yields the fraction done. A broken download goes on from
/// where it stopped.
Stream<double> downloadVoiceModelFiles(Directory dir, {List<String> sources = _sources, List<VoiceFile> files = _model}) async* {
  final sep = Platform.pathSeparator;
  final total = files.fold<int>(0, (a, f) => a + f.bytes);
  var done = 0;
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 30);
  try {
    for (final f in files) {
      if (await _has(dir, f)) {
        done += f.bytes;
        continue;
      }
      final part = File('${dir.path}$sep${f.name}.part');
      final before = done;
      Object? failure;
      for (final source in sources) {
        failure = null;
        try {
          var have = await part.exists() ? await part.length() : 0;
          if (have >= f.bytes) {
            await part.delete();
            have = 0;
          }
          final request = await http.getUrl(Uri.parse('$source${f.name}'));
          if (have > 0) request.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
          final response = await request.close();
          if (response.statusCode != 200 && response.statusCode != 206) throw HttpException('${response.statusCode}');
          final resumed = response.statusCode == 206;
          final hash = Sha256().newHashSink();
          if (resumed) {
            await for (final chunk in part.openRead()) {
              hash.add(chunk);
            }
          }
          done = before + (resumed ? have : 0);
          final out = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
          var shown = done;
          try {
            await for (final chunk in response.timeout(const Duration(seconds: 60))) {
              out.add(chunk);
              hash.add(chunk);
              done += chunk.length;
              if (done - shown > total ~/ 200) {
                shown = done;
                yield done / total;
              }
            }
          } finally {
            await out.close();
          }
          hash.close();
          final hex = [for (final b in (await hash.hash()).bytes) b.toRadixString(16).padLeft(2, '0')].join();
          if (hex != f.sha256) {
            await part.delete();
            throw const HttpException('the file did not arrive whole');
          }
          await part.rename('${dir.path}$sep${f.name}');
          break;
        } catch (e) {
          failure = e;
          done = before;
        }
      }
      if (failure != null) throw failure;
    }
    yield 1;
  } finally {
    http.close(force: true);
  }
}

/// Reads «said.wav» in [dir]. Only relative names reach the command line, so a
/// Windows user name written in Arabic does no harm.
Future<String?> readVoiceFile(String program, Directory dir, {String language = 'ar'}) async {
  const utf = Utf8Codec(allowMalformed: true);
  final r = await Process.run(
    program,
    [
      '--whisper-encoder=small-encoder.int8.onnx',
      '--whisper-decoder=small-decoder.int8.onnx',
      '--tokens=small-tokens.txt',
      '--whisper-language=$language',
      '--whisper-task=transcribe',
      '--num-threads=4',
      'said.wav',
    ],
    workingDirectory: dir.path,
    stdoutEncoding: utf,
    stderrEncoding: utf,
  ).timeout(const Duration(seconds: 90));
  if (r.exitCode != 0) return null;
  return transcriptOf('${r.stdout}\n${r.stderr}');
}
