/// An installed app (phone or computer): never a browser, so no install hint.
abstract final class InstallEnv {
  static bool get inBrowser => false;
  static String get userAgent => '';
  static bool get dismissedForever => true;
  static bool get shownThisVisit => true;
  static void markShown() {}
  static void dismissForever() {}
}
