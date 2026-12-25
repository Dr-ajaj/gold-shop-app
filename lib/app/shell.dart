import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/shops/shop_screens.dart' show NavBuilder;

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
  AppTab(0, 'الرئيسية', Icons.home_outlined, Icons.home_rounded),
  AppTab(1, 'التقارير', Icons.bar_chart_outlined, Icons.bar_chart_rounded),
  AppTab(2, tx('الزبائن', 'العملاء'), Icons.people_outline, Icons.people_rounded),
  AppTab(4, 'الورشة', Icons.handyman_outlined, Icons.handyman_rounded),
  AppTab(3, 'الإعدادات', Icons.settings_outlined, Icons.settings_rounded),
];

/// Tabs a role sees (prototype: التقارير only with the reports permission).
List<AppTab> tabsFor(Role? role) => [
  for (final t in allTabs)
    if (t.branch != 1 || (role?.canSeeReports ?? false)) t,
];

/// Bottom tabs below [desktopBreakpoint] (phones, iPad portrait), side panel
/// from it on (iPad landscape, desktop). Rebuilt on every size change, so
/// rotating the device switches the layout live. Tabs switch only by tapping
/// the navigation (no swipe); the slide animation runs on tap.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell, this.settingsNav, this.bottomNav});

  /// The customer's own bottom bar; null = [BottomNav].
  final NavBuilder? bottomNav;
  final StatefulNavigationShell shell;

  /// Navigator of the الإعدادات tab (its pages are pushed on it).
  final GlobalKey<NavigatorState>? settingsNav;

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
    void go(int i) {
      final b = tabs[i].branch;
      // Sample shop: «الإعدادات» tapped inside one of its pages goes back to
      // the settings list.
      if (b == settingsBranch && b == shell.currentIndex && ref.read(saudiModeProvider)) {
        settingsNav?.currentState?.popUntil((r) => r.isFirst);
      }
      shell.goBranch(b, initialLocation: b == shell.currentIndex);
    }

    if (isDesktopLayout(context)) {
      return Scaffold(
        body: Row(
          children: [
            DesktopSidePanel(tabs: tabs, index: selected, onTap: go, locked: locked),
            Expanded(child: shell),
          ],
        ),
      );
    }
    return Scaffold(body: shell, bottomNavigationBar: bottomNav?.call(tabs: tabs, index: selected, onTap: go, locked: locked) ?? BottomNav(tabs: tabs, index: selected, onTap: go, locked: locked));
  }
}
