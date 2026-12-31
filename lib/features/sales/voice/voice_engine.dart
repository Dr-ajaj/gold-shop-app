/// What the mic button needs from a speech recogniser.
library;

import 'package:flutter/foundation.dart';

abstract interface class VoiceEngine {
  /// Listens once. [onDone] gets what was heard ('' when nothing was), or null
  /// when this device can't listen.
  Future<void> listen({required String localeId, required void Function(String? words) onDone});
  Future<void> stop();
}

/// A recogniser that runs on this computer and needs its language file first
/// (the Windows app: Windows itself understands no Arabic).
abstract interface class ModelVoiceEngine implements VoiceEngine {
  Future<bool> get modelReady;
  int get modelMegabytes;

  /// Fraction downloaded, 0 to 1; ends with an error when the download fails.
  Stream<double> download();

  /// True while the recording is being turned into text.
  ValueListenable<bool> get thinking;
}
