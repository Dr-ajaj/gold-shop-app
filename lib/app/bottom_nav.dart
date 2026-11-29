import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';

class _Tab {
  const _Tab(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon, activeIcon;
}

const _tabs = [
  _Tab('الرئيسية', Icons.home_outlined, Icons.home_rounded),
  _Tab('التقارير', Icons.bar_chart_outlined, Icons.bar_chart_rounded),
  _Tab('الزبائن', Icons.people_outline, Icons.people_rounded),
  _Tab('الإعدادات', Icons.settings_outlined, Icons.settings_rounded),
];

/// Bottom tab bar as in the prototype: card background, hairline top border,
/// label colour for idle tabs, value colour + bold + gold icon for the active one.
class BottomNav extends StatelessWidget {
  const BottomNav({super.key, required this.index, required this.onTap});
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
              for (var i = 0; i < _tabs.length; i++)
                Expanded(
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    label: _tabs[i].label,
                    child: InkResponse(
                      onTap: () => onTap(i),
                      highlightShape: BoxShape.rectangle,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            i == index ? _tabs[i].activeIcon : _tabs[i].icon,
                            size: 25,
                            color: i == index ? c.primaryPress : c.label,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _tabs[i].label,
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
            ],
          ),
        ),
      ),
    );
  }
}
