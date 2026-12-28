import 'package:web/web.dart' as web;

/// The page in a browser: opened as a tab, or from the home screen as an
/// installed app (`display-mode: standalone`, Safari's `navigator.standalone`).
abstract final class InstallEnv {
  static const _never = 'install_hint_never', _shown = 'install_hint_shown';

  static bool get inBrowser {
    try {
      if (web.window.matchMedia('(display-mode: standalone)').matches) return false;
      if (web.window.matchMedia('(display-mode: fullscreen)').matches) return false;
      if (web.window.matchMedia('(display-mode: minimal-ui)').matches) return false;
    } catch (_) {
      return false;
    }
    return true;
  }

  static String get userAgent {
    try {
      return web.window.navigator.userAgent;
    } catch (_) {
      return '';
    }
  }

  static bool get dismissedForever => _read(web.window.localStorage, _never);
  static bool get shownThisVisit => _read(web.window.sessionStorage, _shown);
  static void markShown() => _write(web.window.sessionStorage, _shown);
  static void dismissForever() => _write(web.window.localStorage, _never);

  static bool _read(web.Storage s, String k) {
    try {
      return s.getItem(k) == '1';
    } catch (_) {
      return true; // storage closed (private mode): do not nag
    }
  }

  static void _write(web.Storage s, String k) {
    try {
      s.setItem(k, '1');
    } catch (_) {}
  }
}
