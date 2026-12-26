import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';

import 'bottom_nav.dart' show tabIcon;
import 'shell.dart';

/// The bottom bar turned upright for the phone held sideways: same icons,
/// labels and colours, on the reading-start side (right in Arabic).
class SideRail extends StatelessWidget {
  const SideRail({super.key, required this.tabs, required this.index, required this.onTap, this.locked = const {}});
  final List<AppTab> tabs;
  final Set<int> locked;
  final int index;
  final ValueChanged<int> onTap;

  static const width = 84.0;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final rtl = Directionality.of(context) == TextDirection.rtl, pad = MediaQuery.paddingOf(context);
    final h = MediaQuery.sizeOf(context).height;
    return SizedBox(
      width: width + (rtl ? pad.right : pad.left),
      // Same size while the keyboard is up.
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: h,
          maxHeight: h,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.card,
              border: BorderDirectional(end: BorderSide(color: c.line, width: .5)),
            ),
            child: SafeArea(left: !rtl, right: rtl,
              child: Column(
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
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  tabIcon(tabs[i], locked, Icon(i == index ? tabs[i].activeIcon : tabs[i].icon, size: 25, color: i == index ? c.primaryPress : c.label)),
                                  const SizedBox(height: 2),
                                  Text(
                                    tabs[i].label,
                                    style: TextStyle(fontSize: 11, color: i == index ? c.value : c.label, fontWeight: i == index ? FontWeight.w700 : FontWeight.w400),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
