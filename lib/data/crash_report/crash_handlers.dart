/// Hooks Flutter's error handlers into [CrashReporter] without replacing
/// what was there before (the old handler still runs first).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'crash_report.dart';

/// Platform name sent with each report.
String crashPlatformName() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.windows => 'windows',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.linux => 'linux',
    TargetPlatform.fuchsia => 'fuchsia',
  };
}

void installCrashHandlers(CrashReporter reporter) {
  final prevFlutter = FlutterError.onError;
  FlutterError.onError = (details) {
    prevFlutter?.call(details);
    reporter.record(details.exception, details.stack);
  };
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final prevAsync = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    reporter.record(error, stack);
    // Keep the old behaviour (default: not handled → logged by the engine).
    return prevAsync?.call(error, stack) ?? false;
  };
}
