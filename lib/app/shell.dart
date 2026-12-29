import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/shops/shop_screens.dart' show NavBuilder;

import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show showToast;
import 'package:gold_shop_app/features/tools/locked_tool.dart' show settingsToolLockedMessage;

import 'rail_pages.dart';
import 'rail_prefs.dart';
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
/// open tab goes back one page; sideways the sections follow the finger
/// ([FingerBranchContainer]), and an opened page goes back with it.
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell, this.navKeys = const [], this.bottomNav, this.railWatch});

  /// Watches «الإعدادات» for the rail pages ([railExtras]); null = no rail
  /// pages.
  final RailPageWatch? railWatch;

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
    void goBranch(int b) {
      // A section picked by the user: a rail page left open no longer leads
      // back to where it was opened from.
      railWatch?.returnTo = null;
      // The open tab tapped inside one of its pages goes back one page.
      if (saudi && b == shell.currentIndex && (nav()?.canPop() ?? false)) {
        nav()!.maybePop();
        return;
      }
      // …and at its first page it goes back to the top (Saudi app; switching
      // tabs keeps each tab where it was).
      if (saudi && b == shell.currentIndex) scrollTabToTop(nav()?.context);
      shell.goBranch(b, initialLocation: b == shell.currentIndex);
    }

    void go(int i) => goBranch(tabs[i].branch);

    // Saudi app: «رجوع» in any section opens «الرئيسية»; only there it leaves.
    Widget backHome(Widget child) => PopScope(
      canPop: !saudi || shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: child,
    );

    // Saudi app, side rail only: «المعروضات» and «المخزون» under «العملاء».
    final watch = railWatch;
    final extras = saudi && watch != null ? railExtras(ref) : const <AppTab>[];
    final railTabs = withRailExtras(tabs, extras);
    final railLocked = {...locked, if (extras.isNotEmpty && railStockLocked(ref)) railStockId};
    // The rail's own entries light up while their page is open.
    Widget rail(Widget Function(int index, ValueChanged<int> onTap) build) {
      void tap(int i) {
        final t = railTabs[i];
        if (t.branch >= 0) return goBranch(t.branch);
        if (railLocked.contains(t.branch)) return showToast(context, settingsToolLockedMessage);
        openRailPage(
          id: t.branch,
          nav: () => settingsBranch < navKeys.length ? navKeys[settingsBranch].currentState : null,
          watch: watch!,
          inSettings: shell.currentIndex == settingsBranch,
          toSettings: () => shell.goBranch(settingsBranch),
          // Back returns to the section it was opened from (not «الإعدادات»).
          from: (branch: shell.currentIndex, label: allTabs.firstWhere((x) => x.branch == shell.currentIndex, orElse: () => allTabs.first).label),
          goTo: shell.goBranch,
        );
      }

      if (extras.isEmpty) return build(selected, go);
      return ValueListenableBuilder<int?>(
        valueListenable: watch!.open,
        builder: (_, open, _) {
          final page = shell.currentIndex == settingsBranch && open != null ? railTabs.indexWhere((t) => t.branch == open) : -1;
          return build(page >= 0 ? page : railTabs.indexOf(tabs[selected]), tap);
        },
      );
    }

    if (isDesktopLayout(context)) {
      if (!saudi) {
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
      // Saudi app: a small round button on the rail's edge folds it to icons
      // and back; the choice stays on this device.
      return backHome(
        Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: RailPrefs.collapsed,
            builder: (context, folded, _) => Stack(
              children: [
                Row(
                  children: [
                    rail((i, tap) => DesktopSidePanel(tabs: railTabs, index: i, onTap: tap, locked: railLocked, collapsed: folded)),
                    Expanded(child: shell),
                  ],
                ),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: folded ? DesktopSidePanel.collapsedWidth : DesktopSidePanel.width),
                  duration: DesktopSidePanel.slide,
                  curve: DesktopSidePanel.slideCurve,
                  builder: (_, w, child) => PositionedDirectional(start: w - RailFoldButton.size / 2, top: 14, child: child!),
                  child: RailFoldButton(folded: folded, onTap: RailPrefs.toggle),
                ),
              ],
            ),
          ),
        ),
      );
    }
    ref.watch(landscapeProvider);
    if (isPhoneLandscape(context) && bottomNav == null) {
      return backHome(
        Scaffold(
          body: Row(
            children: [
              rail((i, tap) => SideRail(tabs: railTabs, index: i, onTap: tap, locked: railLocked)),
              // The camera cut-out on the bar's side is the bar's business.
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeRight: Directionality.of(context) == TextDirection.rtl,
                  removeLeft: Directionality.of(context) == TextDirection.ltr,
                  child: shell,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return backHome(Scaffold(body: shell, bottomNavigationBar: bottomNav?.call(tabs: tabs, index: selected, onTap: go, locked: locked) ?? BottomNav(tabs: tabs, index: selected, onTap: go, locked: locked)));
  }
}

/// The round button on the desktop rail's edge: folds the rail to icons and
/// opens it again. The arrow points where the edge will move.
class RailFoldButton extends StatelessWidget {
  const RailFoldButton({super.key, required this.folded, required this.onTap});
  final bool folded;
  final VoidCallback onTap;

  static const size = 28.0;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Tooltip(
      message: folded ? tr('إظهار القائمة') : tr('طيّ القائمة'),
      child: Semantics(
        button: true,
        label: folded ? tr('إظهار القائمة') : tr('طيّ القائمة'),
        excludeSemantics: true,
        child: Material(
          key: const ValueKey('railFold'),
          color: c.card,
          shape: CircleBorder(side: BorderSide(color: c.line)),
          elevation: 1,
          shadowColor: c.text.withValues(alpha: .25),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
              dimension: size,
              child: AnimatedRotation(
                turns: folded ? .5 : 0,
                duration: DesktopSidePanel.slide,
                curve: DesktopSidePanel.slideCurve,
                // chevron_left follows the reading direction: it points at
                // the rail's edge in Arabic too.
                child: Icon(Icons.chevron_left_rounded, size: 20, color: c.label),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Scrolls every vertical list of the open tab's page back to its top: the
/// open tab tapped again on the bottom bar or the rail.
void scrollTabToTop(BuildContext? tab) {
  if (tab == null) return;
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final p = (e.state as ScrollableState).position;
      if (p.axis == Axis.vertical && p.hasPixels && p.pixels > p.minScrollExtent) {
        p.animateTo(p.minScrollExtent, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic);
      }
    }
    e.visitChildren(visit);
  }

  (tab as Element).visitChildren(visit);
}
