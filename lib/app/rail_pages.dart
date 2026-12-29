/// «المعروضات» and «المخزون» in the side rail (desktop, phone held sideways),
/// right under «العملاء». Saudi app only; the phone held upright keeps its
/// bottom bar, and both stay in «أدوات المحل» as before.
///
/// They are not sections of their own: the rail opens the same pages on the
/// «الإعدادات» branch (where «أدوات المحل» opens them). Opened from another
/// section, their back goes to that section (his word, 2026-12-28): the back
/// button names it, and «رجوع» on the phone takes it there too.
library;

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/pieces_page.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart' show SubPageBackLabel;

import 'shell.dart';

/// Rail-only entries carry these (negative, never a router branch).
const railPiecesId = -1, railStockId = -2;

/// The rail-only entries this shop and user get, as [AppTab]s.
List<AppTab> railExtras(WidgetRef ref) => [
  if (ref.watch(piecesRepoProvider) != null) AppTab(railPiecesId, tr('المعروضات'), Icons.diamond_outlined, Icons.diamond_rounded),
  AppTab(railStockId, tr('المخزون'), Icons.inventory_2_outlined, Icons.inventory_2_rounded),
];

/// «المخزون» follows the «أدوات المحل» switch, as in the settings list.
bool railStockLocked(WidgetRef ref) => !ref.watch(featureOpenProvider(Features.settingsTools));

/// [tabs] with [extras] right after «العملاء».
List<AppTab> withRailExtras(List<AppTab> tabs, List<AppTab> extras) {
  if (extras.isEmpty) return tabs;
  final at = tabs.indexWhere((t) => t.branch == customersBranch) + 1;
  final i = at == 0 ? (tabs.isEmpty ? 0 : 1) : at;
  return [...tabs.take(i), ...extras, ...tabs.skip(i)];
}

Widget railPage(int id) => id == railPiecesId ? const PiecesPage() : const StockPage();

String _name(int id) => 'rail:$id';

/// Watches the «الإعدادات» navigator: which rail page sits right above its
/// root (null = none), so the rail can light it up.
class RailPageWatch extends NavigatorObserver {
  final open = ValueNotifier<int?>(null);
  final _stack = <Route<dynamic>>[];

  /// The section a rail page was opened from (null = «الإعدادات» itself):
  /// its back returns there. Cleared when the user picks a section.
  ({int branch, String label})? returnTo;

  /// Goes to a section (set by [openRailPage]).
  void Function(int branch)? _goTo;

  /// True while [openRailPage] swaps one rail page for another.
  bool _swapping = false;

  /// The rail page [id] is open, with [above] pages on top of it.
  int above(int id) => open.value == id ? _stack.length - 2 : 0;

  void _update() {
    final n = _stack.length > 1 ? _stack[1].settings.name : null;
    final v = n != null && n.startsWith('rail:') ? int.tryParse(n.substring(5)) : null;
    if (v == open.value) return;
    // The navigator reports while it builds: tell the rail after the frame.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _update());
    } else {
      open.value = v;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.add(route);
    _update();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _update();
    // Back out of a rail page opened from another section: go there.
    final r = returnTo, go = _goTo;
    if (_swapping || r == null || go == null || !(route.settings.name?.startsWith('rail:') ?? false)) return;
    returnTo = null;
    Future.microtask(() => go(r.branch));
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _stack.remove(route);
    _update();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) {
      _stack[i] = newRoute;
    } else if (newRoute != null) {
      _stack.add(newRoute);
    }
    _update();
  }
}

/// Opens rail page [id] on the «الإعدادات» branch, on top of its root.
/// Tapped again while open, it goes back one page (as an open section does).
/// [from] is the section the user is in when it is not «الإعدادات»: back
/// returns there ([goTo]) rather than to «الإعدادات».
void openRailPage({
  required int id,
  required NavigatorState? Function() nav,
  required RailPageWatch watch,
  required void Function() toSettings,
  required bool inSettings,
  ({int branch, String label})? from,
  void Function(int branch)? goTo,
}) {
  // From «الإعدادات» with another rail page open, that page's way back stays.
  if (!inSettings) {
    watch.returnTo = from;
  } else if (watch.open.value == null) {
    watch.returnTo = null;
  }
  watch._goTo = goTo;
  // From another section the section slides in already showing the page.
  Route<void> route() => PageRouteBuilder<void>(
    settings: RouteSettings(name: _name(id)),
    transitionDuration: inSettings ? const Duration(milliseconds: 300) : Duration.zero,
    reverseTransitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) {
      final back = watch.returnTo;
      return back == null ? railPage(id) : SubPageBackLabel(label: back.label, child: railPage(id));
    },
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
  );
  void show(NavigatorState n) {
    if (watch.open.value == id) {
      if (watch.above(id) > 0) n.maybePop();
      return;
    }
    watch._swapping = true;
    n.popUntil((r) => r.isFirst);
    watch._swapping = false;
    n.push(route());
  }

  final n = nav();
  if (n != null) show(n);
  if (!inSettings) toSettings();
  if (n == null) {
    // «الإعدادات» not built yet: it is after this frame.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      final m = nav();
      if (m != null) show(m);
    });
  }
}
