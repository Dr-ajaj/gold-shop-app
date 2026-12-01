import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';

import 'bottom_nav.dart';
import 'desktop_panel.dart';
import 'tab_transitions.dart';

/// One tab of the shell (branch index in the router).
class AppTab {
  const AppTab(this.branch, this.label, this.icon, this.activeIcon);
  final int branch;
  final String label;
  final IconData icon, activeIcon;
}

const allTabs = [
  AppTab(0, 'الرئيسية', Icons.home_outlined, Icons.home_rounded),
  AppTab(1, 'التقارير', Icons.bar_chart_outlined, Icons.bar_chart_rounded),
  AppTab(2, 'الزبائن', Icons.people_outline, Icons.people_rounded),
  AppTab(3, 'الإعدادات', Icons.settings_outlined, Icons.settings_rounded),
];

/// Tabs a role sees (prototype: التقارير only with the reports permission).
List<AppTab> tabsFor(Role? role) => [
  for (final t in allTabs)
    if (t.branch != 1 || (role?.canSeeReports ?? false)) t,
];

/// Width from which the tab bar becomes a side rail (iPad / Windows).
const railBreakpoint = 700.0;

/// Bottom tabs on phones, NavigationRail on tablets, side panel on desktop.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = tabsFor(ref.watch(currentRoleProvider));
    final selected = tabs.indexWhere((t) => t.branch == shell.currentIndex).clamp(0, tabs.length - 1);
    void go(int i) {
      final b = tabs[i].branch;
      shell.goBranch(b, initialLocation: b == shell.currentIndex);
    }

    // The content follows the finger: swipe right → the tab on the left of
    // the bar slides in from the left, swipe left → the tab on the right
    // slides in from the right (see [swipeTarget]).
    final rtl = Directionality.of(context) == TextDirection.rtl;
    void swipe(bool fingerToRight) {
      final target = swipeTarget(selected: selected, count: tabs.length, fingerToRight: fingerToRight, rtl: rtl);
      if (target != null) go(target);
    }

    // No tab swipe while a sub page or sheet is open on the current tab.
    bool canSwipe() => !(shell.route.branches[shell.currentIndex].navigatorKey.currentState?.canPop() ?? false);
    final body = TabSwipe(onSwipe: swipe, enabled: canSwipe, child: shell);

    // Desktop: side panel, no swipe (mouse / keyboard).
    if (isDesktopLayout(context)) {
      return Scaffold(
        body: Row(
          children: [
            DesktopSidePanel(tabs: tabs, index: selected, onTap: go),
            Expanded(child: shell),
          ],
        ),
      );
    }

    final wide = MediaQuery.sizeOf(context).width >= railBreakpoint;
    if (!wide) {
      return Scaffold(body: body, bottomNavigationBar: BottomNav(tabs: tabs, index: selected, onTap: go));
    }
    final c = context.shop;
    return Scaffold(
      body: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: c.card,
              border: BorderDirectional(end: BorderSide(color: c.line, width: .5)),
            ),
            child: NavigationRail(
              backgroundColor: c.card,
              selectedIndex: selected,
              onDestinationSelected: go,
              labelType: NavigationRailLabelType.all,
              indicatorColor: c.soft,
              selectedIconTheme: IconThemeData(color: c.primaryPress, size: 25),
              unselectedIconTheme: IconThemeData(color: c.label, size: 25),
              selectedLabelTextStyle: TextStyle(color: c.value, fontWeight: FontWeight.w700, fontSize: 12),
              unselectedLabelTextStyle: TextStyle(color: c.label, fontSize: 12),
              destinations: [
                for (final t in tabs)
                  NavigationRailDestination(icon: Icon(t.icon), selectedIcon: Icon(t.activeIcon), label: Text(t.label)),
              ],
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 900), child: body),
            ),
          ),
        ],
      ),
    );
  }
}
