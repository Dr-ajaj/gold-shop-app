import 'package:gold_core/gold_core.dart' show tr;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/features/settings/widgets/update_sheet.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';

import 'shell.dart';

/// Desktop navigation: an extended [NavigationRail] on the reading-start side
/// (right in RTL) with the shop logo on top. Same tabs, icons and colours as
/// the bottom bar.
class DesktopSidePanel extends ConsumerWidget {
  const DesktopSidePanel({super.key, required this.tabs, required this.index, required this.onTap, this.locked = const {}});
  final List<AppTab> tabs;
  final Set<int> locked;
  final int index;
  final ValueChanged<int> onTap;

  static const width = 224.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    Widget badged(AppTab t, Widget icon) => t.branch == settingsBranch
        ? UpdateBadgeDot(child: icon)
        : LockBadge(locked: locked.contains(t.branch), size: 12, child: icon);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        border: BorderDirectional(end: BorderSide(color: c.line, width: .5)),
      ),
      child: NavigationRail(
        key: const ValueKey('desktopPanel'),
        extended: true,
        minExtendedWidth: width,
        backgroundColor: c.card,
        selectedIndex: index,
        onDestinationSelected: onTap,
        indicatorColor: c.soft,
        selectedIconTheme: IconThemeData(color: c.primaryPress, size: 25),
        unselectedIconTheme: IconThemeData(color: c.label, size: 25),
        selectedLabelTextStyle: TextStyle(color: c.value, fontWeight: FontWeight.w700, fontSize: 15),
        unselectedLabelTextStyle: TextStyle(color: c.label, fontSize: 15),
        leading: SizedBox(
          width: width - 32,
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 20),
            child: Column(
              children: [
                GoldLogo(width: 150, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
                Text(tr(shop.taglineAr), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
        ),
        destinations: [
          for (final t in tabs)
            NavigationRailDestination(
              icon: badged(t, Icon(t.icon)),
              selectedIcon: badged(t, Icon(t.activeIcon)),
              label: Text(t.label),
            ),
        ],
      ),
    );
  }
}
