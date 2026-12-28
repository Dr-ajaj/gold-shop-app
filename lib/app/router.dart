import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart' show saudiModeProvider;
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/workshop/workshop_screen.dart';
import 'package:gold_shop_app/shops/shop_screens.dart';

import 'back_steps.dart';
import 'rail_pages.dart' show RailPageWatch;
import 'routes.dart';
import 'shell.dart';
import 'tab_transitions.dart';

/// Turns the auth stream into a [Listenable] for go_router.
class AuthRefresh extends ChangeNotifier {
  AuthRefresh(AuthService auth) {
    _sub = auth.watch().listen((_) => notifyListeners());
  }
  late final StreamSubscription<AuthState> _sub;
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

/// Redirect rules: nothing but the login gate before sign-in, tabs per role.
String? authRedirect(AuthState s, String location) {
  final atLogin = location == Routes.login, atSplash = location == Routes.splash;
  switch (s.status) {
    case AuthStatus.unknown:
      return atSplash ? null : Routes.splash;
    case AuthStatus.signedOut:
    case AuthStatus.notMember:
    case AuthStatus.blocked:
    case AuthStatus.expired:
    case AuthStatus.needsCode:
      return atLogin ? null : Routes.login;
    case AuthStatus.developer:
      return location == Routes.admin ? null : Routes.admin;
    case AuthStatus.signedIn:
      if (atLogin || atSplash || location == '/') return Routes.main;
      if (location == Routes.admin && !s.isDeveloper) return Routes.main;
      final role = s.user!.role;
      if (location.startsWith(Routes.reports) && !role.canSeeReports) return Routes.main;
      return null;
  }
}

/// App router. Feature screens are the tab roots:
/// [SalesScreen] (الرئيسية) · [ReportsScreen] · [CustomersScreen] · [SettingsScreen].
/// Sub pages can be pushed with `Navigator.push` or added as child routes here.
///
/// [screens]: the customer's own screens, where they have any. [steps]: counts
/// what the back button has to close (web).
GoRouter buildRouter({required AuthService auth, String? initialLocation, ShopScreens screens = ShopScreens.template, BackSteps? steps}) {
  final refresh = AuthRefresh(auth);
  // One per branch, by branch index (shell: tab re-tap and swipe back).
  final navKeys = [for (var i = 0; i < 5; i++) GlobalKey<NavigatorState>(debugLabel: 'tab$i')];
  // The rail's «المعروضات» and «المخزون» open on «الإعدادات» (Saudi app).
  final railWatch = RailPageWatch();
  return GoRouter(
    initialLocation: initialLocation ?? Routes.splash,
    refreshListenable: refresh,
    observers: [?steps?.root],
    redirect: (context, state) => authRedirect(auth.current, state.matchedLocation),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => Routes.main),
      GoRoute(path: Routes.splash, builder: (_, _) => const SplashScreen()),
      GoRoute(path: Routes.login, builder: (_, _) => screens.login?.call() ?? const LoginScreen()),
      GoRoute(path: Routes.admin, builder: (_, _) => const AdminScreen()),
      StatefulShellRoute(
        // Each section counts its own pages ([BackSteps]), not the root too.
        notifyRootObserver: false,
        builder: (context, state, shell) => AppShell(shell: shell, navKeys: navKeys, bottomNav: screens.bottomNav, railWatch: railWatch),
        // Tabs stay alive like an indexed stack but slide when switching.
        // The Saudi app's follow the finger (not in the wide desktop layout).
        navigatorContainerBuilder: (context, shell, children) => Consumer(
          builder: (context, ref, _) => ref.watch(saudiModeProvider)
              ? FingerBranchContainer(
                  currentIndex: shell.currentIndex,
                  order: tabOrder,
                  places: {for (final t in tabsFor(ref.watch(currentRoleProvider))) t.branch},
                  onBranch: shell.goBranch,
                  canDrag: () => !isDesktopLayout(context) && !(navKeys[shell.currentIndex].currentState?.canPop() ?? false),
                  children: children,
                )
              : SlidingBranchContainer(currentIndex: shell.currentIndex, order: tabOrder, children: children),
        ),
        branches: [
          StatefulShellBranch(navigatorKey: navKeys[0], observers: [?steps?.tabs[0]], routes: [GoRoute(path: Routes.main, builder: (_, _) => screens.home?.call() ?? const SalesScreen())]),
          StatefulShellBranch(navigatorKey: navKeys[1], observers: [?steps?.tabs[1]], routes: [GoRoute(path: Routes.reports, builder: (_, _) => LockedTab(tool: Features.reports, title: tr('التقارير'), message: tr('التقارير غير مفعّلة لهذا المحل'), builder: (_) => screens.reports?.call() ?? const ReportsScreen()))]),
          StatefulShellBranch(navigatorKey: navKeys[2], observers: [?steps?.tabs[2]], routes: [GoRoute(path: Routes.customers, builder: (_, _) => LockedTab(tool: Features.customers, title: tx('الزبائن', 'العملاء'), message: tx('الزبائن غير مفعّلين لهذا المحل', 'سجل العملاء غير مفعّل لهذا المحل'), builder: (_) => screens.customers?.call() ?? const CustomersScreen()))]),
          StatefulShellBranch(navigatorKey: navKeys[3], observers: [?steps?.tabs[3], railWatch], routes: [GoRoute(path: Routes.settings, builder: (_, _) => screens.settings?.call() ?? const SettingsScreen())]),
          StatefulShellBranch(navigatorKey: navKeys[4], observers: [?steps?.tabs[4]], routes: [GoRoute(path: Routes.workshop, builder: (_, _) => screens.workshop?.call() ?? const WorkshopScreen())]),
        ],
      ),
    ],
  );
}

/// Shown while the saved session is restored.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: GoldLogo(width: 180)));
}
