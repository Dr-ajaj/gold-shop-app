import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart' show ValueNotifier;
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

  /// iPadOS asks for the desktop site and reads as a Mac: only its touch
  /// points tell it apart.
  static int get maxTouchPoints {
    try {
      return web.window.navigator.maxTouchPoints;
    } catch (_) {
      return 0;
    }
  }

  /// Chrome / Edge / Samsung Internet offered their own install
  /// (`beforeinstallprompt`), kept for the «ثبّت التطبيق» button.
  static final promptReady = ValueNotifier<bool>(false);

  /// Installed from this page (`appinstalled`, or the prompt accepted).
  static final installed = ValueNotifier<bool>(false);

  static JSObject? _event;
  static bool _listening = false;

  /// Starts listening (the Saudi base, early in main). An offer made before
  /// the app loaded is picked up from `window.__installPrompt` when the page
  /// keeps it (the optional line of web/index.html).
  static void listen() {
    if (_listening) return;
    _listening = true;
    try {
      final early = globalContext['__installPrompt'];
      if (early != null && early.isA<JSObject>()) _keep(early as JSObject);
      web.window.addEventListener(
        'beforeinstallprompt',
        ((web.Event e) {
          e.preventDefault(); // our own button, not the browser's bar
          _keep(e);
        }).toJS,
      );
      web.window.addEventListener(
        'appinstalled',
        ((web.Event _) {
          _event = null;
          promptReady.value = false;
          installed.value = true;
        }).toJS,
      );
    } catch (_) {}
  }

  static void _keep(JSObject e) {
    _event = e;
    promptReady.value = true;
  }

  /// The browser's own install window. `accepted`, `dismissed`, or
  /// `unavailable` (nothing offered: the steps are shown instead). An offer
  /// works once, so it is dropped either way.
  static Future<String> prompt() async {
    final e = _event;
    if (e == null) return 'unavailable';
    _event = null;
    promptReady.value = false;
    try {
      e.callMethod<JSAny?>('prompt'.toJS);
      final choice = await (e['userChoice'] as JSPromise<JSObject>).toDart;
      final outcome = (choice['outcome'] as JSString?)?.toDart ?? 'dismissed';
      if (outcome == 'accepted') installed.value = true;
      return outcome;
    } catch (_) {
      return 'unavailable';
    }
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
