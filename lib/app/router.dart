import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';

import 'bottom_nav.dart';
import 'routes.dart';

GoRouter buildRouter({String initialLocation = Routes.login}) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    GoRoute(path: '/', redirect: (_, _) => Routes.login),
    GoRoute(path: Routes.login, builder: (_, _) => const LoginScreen()),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => Scaffold(
        body: shell,
        bottomNavigationBar: BottomNav(
          index: shell.currentIndex,
          onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        ),
      ),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: Routes.main, builder: (_, _) => const SalesScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: Routes.reports, builder: (_, _) => const ReportsScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: Routes.customers, builder: (_, _) => const CustomersScreen())],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: Routes.settings, builder: (_, _) => const SettingsScreen())],
        ),
      ],
    ),
  ],
);
