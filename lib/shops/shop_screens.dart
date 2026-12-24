import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/app/shell.dart' show AppTab;

/// A screen made for one customer.
typedef ScreenBuilder = Widget Function();

/// The customer's own bottom bar (phones). [index] is a position in [tabs];
/// [locked] holds the branches the plan keeps closed.
typedef NavBuilder = Widget Function({required List<AppTab> tabs, required int index, required ValueChanged<int> onTap, required Set<int> locked});

/// Screens of a customer who wants a different interface. Anything left null
/// is the template's screen, so a customer can change one and keep the rest.
///
/// A custom screen only draws: it reads and writes through the same providers
/// (`salesRepoProvider`, `pricesStateProvider`…) and `gold_core` does the
/// calculation, so the numbers are the template's numbers.
@immutable
class ShopScreens {
  const ShopScreens({this.login, this.home, this.reports, this.customers, this.settings, this.workshop, this.bottomNav});

  final ScreenBuilder? login, home, reports, customers, settings, workshop;
  final NavBuilder? bottomNav;

  /// The template as it is.
  static const template = ShopScreens();
}
