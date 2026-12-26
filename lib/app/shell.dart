import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/shops/shop_screens.dart' show NavBuilder;

import 'package:gold_shop_app/core/layout/landscape.dart';
import 'side_rail.dart';
import 'bottom_nav.dart';
import 'desktop_panel.dart';

/// One tab of the shell (branch index in the router).
class AppTab {
  const AppTab(this.branch, this.label, this.icon, this.activeIcon);
  final int branch;
  final String label;
  final IconData icon, activeIcon;
}

/// Branch of الإعدادات (carries the update dot).
const settingsBranch = 3;

/// «التقارير» and «العملاء»: locked when the shop's package closes them.
const reportsBranch = 1, customersBranch = 2;

/// Branch of الورشة (a tool: tilted lock while the shop has not opened it).
const workshopBranch = 4;

List<AppTab> get allTabs => [
  AppTab(0, tr('الرئيسية'), Icons.home_outlined, Icons.home_rounded),
  AppTab(1, tr('التقارير'), Icons.bar_chart_outlined, Icons.bar_chart_rounded),
  AppTab(2, tx('الزبائن', 'العملاء'), Icons.people_outline, Icons.people_rounded),
  AppTab(4, tr('الورشة'), Icons.handyman_outlined, Icons.handyman_rounded),
  AppTab(3, tr('الإعدادات'), Icons.settings_outlined, Icons.settings_rounded),
];

/// Branch indexes in the order of the tab bar.
List<int> get tabOrder => [for (final t in allTabs) t.branch];

/// Tabs a role sees (prototype: التقارير only with the reports permission).
List<AppTab> tabsFor(Role? role) => [
  for (final t in allTabs)
    if (t.branch != 1 || (role?.canSeeReports ?? false)) t,
];

/// Bottom tabs below [desktopBreakpoint] (phones, iPad portrait), side panel
/// from it on (iPad landscape, desktop). Rebuilt on every size change, so
/// rotating the device switches the layout live. Saudi app only: tapping the
/// open tab goes back one page, and a horizontal swipe switches tabs (at a
/// tab's first page) or goes back (inside a page).
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell, this.navKeys = const [], this.bottomNav});

  /// The customer's own bottom bar; null = [BottomNav].
  final NavBuilder? bottomNav;
  final StatefulNavigationShell shell;

  /// Navigator of each tab, by branch index (the tab's pages are pushed on it).
  final List<GlobalKey<NavigatorState>> navKeys;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(syncNoticesProvider, (_, n) {
      final text = n.value?.text;
      if (text == null) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text, textAlign: TextAlign.center), duration: const Duration(seconds: 8)));
    });
    final tabs = tabsFor(ref.watch(currentRoleProvider));
    final locked = {
      if (!ref.watch(featureOpenProvider(Features.workshop))) workshopBranch,
      if (!ref.watch(featureOpenProvider(Features.reports))) reportsBranch,
      if (!ref.watch(featureOpenProvider(Features.customers))) customersBranch,
    };
    final selected = tabs.indexWhere((t) => t.branch == shell.currentIndex).clamp(0, tabs.length - 1);
    final saudi = ref.watch(saudiModeProvider);
    NavigatorState? nav() => shell.currentIndex < navKeys.length ? navKeys[shell.currentIndex].currentState : null;
    void go(int i) {
      final b = tabs[i].branch;
      // The open tab tapped inside one of its pages goes back one page.
      if (saudi && b == shell.currentIndex && (nav()?.canPop() ?? false)) {
        nav()!.maybePop();
        return;
      }
      shell.goBranch(b, initialLocation: b == shell.currentIndex);
    }

    // Arabic: a page came in from the left, so it goes back with a swipe to
    // the left; the next tab sits on the left, so a swipe to the right.
    void swipe(bool toRight) {
      final forward = toRight == (Directionality.of(context) == TextDirection.rtl);
      if (nav()?.canPop() ?? false) {
        if (!forward) nav()!.maybePop();
        return;
      }
      final next = selected + (forward ? 1 : -1);
      if (next >= 0 && next < tabs.length) go(next);
    }

    // Saudi app: «رجوع» in any section opens «الرئيسية»; only there it leaves.
    Widget backHome(Widget child) => PopScope(
      canPop: !saudi || shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: child,
    );

    if (isDesktopLayout(context)) {
      return backHome(
        Scaffold(
          body: Row(
            children: [
              DesktopSidePanel(tabs: tabs, index: selected, onTap: go, locked: locked),
              Expanded(child: shell),
            ],
          ),
        ),
      );
    }
    final body = saudi ? TabSwipe(onSwipe: swipe, child: shell) : shell;
    ref.watch(landscapeProvider);
    if (isPhoneLandscape(context) && bottomNav == null) {
      return backHome(
        Scaffold(
          body: Row(
            children: [
              SideRail(tabs: tabs, index: selected, onTap: go, locked: locked),
              // The camera cut-out on the bar's side is the bar's business.
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeRight: Directionality.of(context) == TextDirection.rtl,
                  removeLeft: Directionality.of(context) == TextDirection.ltr,
                  child: body,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return backHome(Scaffold(body: body, bottomNavigationBar: bottomNav?.call(tabs: tabs, index: selected, onTap: go, locked: locked) ?? BottomNav(tabs: tabs, index: selected, onTap: go, locked: locked)));
  }
}

/// A sideways swipe over [child]. It answers while the finger still moves,
/// after [distance]; a quick short flick counts too. Once per touch.
class TabSwipe extends StatefulWidget {
  const TabSwipe({super.key, required this.onSwipe, required this.child});
  final void Function(bool toRight) onSwipe;
  final Widget child;

  static const distance = 48.0, flick = 250.0;

  @override
  State<TabSwipe> createState() => _TabSwipeState();
}

class _TabSwipeState extends State<TabSwipe> {
  double _dx = 0;
  bool _done = false;

  void _fire(double way) {
    _done = true;
    widget.onSwipe(way > 0);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const ValueKey('tabSwipe'),
    onHorizontalDragStart: (_) => (_dx = 0, _done = false),
    onHorizontalDragUpdate: (d) {
      _dx += d.delta.dx;
      if (!_done && _dx.abs() >= TabSwipe.distance) _fire(_dx);
    },
    onHorizontalDragEnd: (d) {
      final v = d.primaryVelocity ?? 0;
      if (!_done && v.abs() >= TabSwipe.flick) _fire(v);
    },
    child: widget.child,
  );
}
