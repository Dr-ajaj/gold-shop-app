import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

/// Flutter stops writing to the browser's history; [BackHistory] does it.
/// Call before runApp. The address then never names the section, which a
/// reload did not use anyway (it opens «الرئيسية»).
void ownBrowserHistory() => ui_web.urlStrategy = null;

/// Keeps as many history entries behind the page as there are steps back.
/// At depth 0 there are none, so the phone itself closes the app.
class BackHistory {
  BackHistory({required this.depth, required this.back});
  final int Function() depth;

  /// One step back in the app.
  final Future<void> Function() back;

  /// Where the browser is now.
  int _at = 0;

  /// A `history.go` of ours is on its way / a press of back is being handled.
  bool _going = false, _backing = false;

  late final _listener = ((web.PopStateEvent e) => _onPop(_read(e.state))).toJS;

  /// Entries are marked with their depth: `{"step": 2}`.
  static int _read(JSAny? state) {
    final m = state.dartify();
    return m is Map && m['step'] is num ? (m['step'] as num).toInt() : 0;
  }

  static JSAny? _mark(int n) => {'step': n}.jsify();

  void start() {
    final h = web.window.history;
    _at = _read(h.state);
    // Drops what an e-mail link left in the address (already read).
    h.replaceState(_mark(_at), '', web.window.location.pathname + web.window.location.search);
    web.window.addEventListener('popstate', _listener);
    sync();
  }

  void stop() => web.window.removeEventListener('popstate', _listener);

  void sync() {
    if (_going || _backing) return;
    final want = depth();
    while (_at < want) {
      web.window.history.pushState(_mark(++_at), '');
    }
    if (_at > want) {
      _going = true;
      web.window.history.go(want - _at);
    }
  }

  Future<void> _onPop(int at) async {
    final ours = _going, was = _at;
    _going = false;
    _at = at;
    // Ours, or the browser's «forward», which has nothing to open.
    if (ours || at >= was) return sync();
    if (_backing) return;
    _backing = true;
    try {
      for (var i = was; i > _at && depth() > _at; i--) {
        await back();
      }
    } finally {
      _backing = false;
      sync();
    }
  }
}
