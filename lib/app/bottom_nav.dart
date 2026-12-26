import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/settings/widgets/update_sheet.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';

import 'shell.dart';

/// Bottom tab bar as in the prototype: card background, hairline top border,
/// label colour for idle tabs, value colour + bold + gold icon for the active one.
class BottomNav extends StatelessWidget {
  const BottomNav({super.key, required this.tabs, required this.index, required this.onTap, this.locked = const {}});
  final List<AppTab> tabs;
  final Set<int> locked;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.card,
        border: Border(top: BorderSide(color: c.line, width: .5)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (var i = 0; i < tabs.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    label: tabs[i].label,
                    child: InkResponse(
                      onTap: () => onTap(i),
                      highlightShape: BoxShape.rectangle,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            tabIcon(
                              tabs[i],
                              locked,
                              Icon(
                                i == index ? tabs[i].activeIcon : tabs[i].icon,
                                size: 25,
                                color: i == index ? c.primaryPress : c.label,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tabs[i].label,
                              style: TextStyle(
                                fontSize: 11,
                                color: i == index ? c.value : c.label,
                                fontWeight: i == index ? FontWeight.w700 : FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The settings tab carries the «تحديث جديد» dot.
Widget tabIcon(AppTab t, Set<int> locked, Widget icon) => t.branch == settingsBranch
    ? UpdateBadgeDot(child: icon)
    : LockBadge(locked: locked.contains(t.branch), size: 12, child: icon);
