/// The phone's back button in the Saudi app: out of a window, out of a page,
/// from any section to «الرئيسية», and from there out of the app.
library;

import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'back_history_stub.dart' if (dart.library.js_interop) 'back_history_web.dart';
import 'routes.dart';

/// Counts the pages, sheets and dialogs opened on one navigator (the
/// sections themselves are go_router pages and are not counted).
class OpenPages extends NavigatorObserver {
  OpenPages(this.onChange);
  final VoidCallback onChange;
  int _open = 0;

  /// 0 when its navigator is gone (signed out).
  int get count => navigator == null ? 0 : _open;

  void _add(int n) {
    _open = (_open + n).clamp(0, 1 << 20);
    onChange();
  }

  static bool _counts(Route<dynamic>? r) => r != null && r.settings is! Page;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) _open = 0; // a new navigator
    if (_counts(route)) _add(1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _add(-1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_counts(route)) _add(-1);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _add((_counts(newRoute) ? 1 : 0) - (_counts(oldRoute) ? 1 : 0));
}

/// How many times «رجوع» works before the app closes. On the web the browser
/// is given exactly that many history entries ([BackHistory]); without this it
/// keeps one for every section visited and walks back through all of them.
class BackSteps {
  BackSteps({required int tabs}) {
    root = OpenPages(_changed);
    this.tabs = [for (var i = 0; i < tabs; i++) OpenPages(_changed)];
  }

  late final OpenPages root;

  /// By branch index.
  late final List<OpenPages> tabs;

  static const _branches = [Routes.main, Routes.reports, Routes.customers, Routes.settings, Routes.workshop];

  GoRouter? _router;
  BackHistory? _history;
  bool _queued = false;

  int get depth {
    final path = _router?.routerDelegate.currentConfiguration.uri.path ?? '';
    final branch = _branches.indexOf(path);
    if (branch < 0) return root.count; // sign-in, splash, developer panel
    return root.count + tabs[branch].count + (branch == 0 ? 0 : 1);
  }

  /// Web only: takes the browser's back button.
  void attach(GoRouter router) {
    _router = router;
    _history = BackHistory(depth: () => depth, back: () async {
      await router.routerDelegate.popRoute();
      await WidgetsBinding.instance.endOfFrame;
    })..start();
    router.routerDelegate.addListener(_changed);
  }

  void detach() {
    _router?.routerDelegate.removeListener(_changed);
    _history?.stop();
    _router = _history = null;
  }

  /// Once per round of changes, after the navigators settled.
  void _changed() {
    if (_history == null || _queued) return;
    _queued = true;
    Timer.run(() {
      _queued = false;
      _history?.sync();
    });
  }
}
