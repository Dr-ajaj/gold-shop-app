import 'package:flutter/foundation.dart' show ValueNotifier;

/// An installed app (phone or computer): never a browser, so no install hint
/// and no «ثبّت التطبيق» button.
abstract final class InstallEnv {
  static bool get inBrowser => false;
  static String get userAgent => '';
  static int get maxTouchPoints => 0;
  static final promptReady = ValueNotifier<bool>(false);
  static final installed = ValueNotifier<bool>(false);
  static void listen() {}
  static Future<String> prompt() async => 'unavailable';
  static bool get dismissedForever => true;
  static bool get shownThisVisit => true;
  static void markShown() {}
  static void dismissForever() {}
}
