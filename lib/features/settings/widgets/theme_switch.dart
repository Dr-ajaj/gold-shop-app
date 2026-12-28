import 'package:gold_core/gold_core.dart' show tr;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/theme_reveal.dart';
import 'package:gold_shop_app/data/sync/app_theme_choice.dart';

/// «الثيم» light ⇄ dark: the new look spreads from [from] (the switch) over
/// the whole screen, or shrinks back into it.
Future<void> flipTheme(BuildContext context, {GlobalKey? from}) async {
  final toDark = !AppThemeChoice.dark.value;
  final box = from?.currentContext?.findRenderObject() as RenderBox?;
  final size = MediaQuery.sizeOf(context);
  final origin = box != null && box.hasSize ? box.localToGlobal(box.size.center(Offset.zero)) : Offset(size.width / 2, size.height / 2);
  void apply() => AppThemeChoice.choose(toDark: toDark);
  final reveal = ThemeReveal.maybeOf(context);
  if (reveal == null) return apply();
  await reveal.run(origin: origin, toDark: toDark, apply: apply);
}

/// The switch of «الثيم»: a moon on gold when dark, a sun when light.
class ThemeSwitch extends StatelessWidget {
  const ThemeSwitch({super.key, required this.dark, required this.onChanged});
  final bool dark;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      toggled: dark,
      label: tr('الثيم الداكن'),
      child: Switch(
        value: dark,
        onChanged: onChanged,
        thumbIcon: WidgetStatePropertyAll(Icon(dark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, size: 16, color: dark ? c.primaryPress : c.label)),
        activeThumbColor: c.card,
        activeTrackColor: c.primary,
        inactiveThumbColor: Colors.white,
        inactiveTrackColor: c.line,
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}
