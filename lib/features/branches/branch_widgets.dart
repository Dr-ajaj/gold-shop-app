import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

/// The branch store, rebuilding the caller when it changes; null = one shop.
BranchStore? watchBranches(WidgetRef ref) {
  final store = ref.watch(branchesProvider);
  if (store != null) ref.watch(branchTickProvider);
  return store;
}

/// «كل الأفرع / …» for whoever sees more than one branch; nothing otherwise.
class BranchPicker extends ConsumerWidget {
  const BranchPicker({super.key, this.bottom = 12});
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = watchBranches(ref);
    if (s == null || s.lockedTo != null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Seg<String>(
        key: const ValueKey('branchPicker'),
        small: true,
        options: [('', tr('كل الأفرع')), for (final e in BranchStore.names.entries) (e.key, e.value)],
        value: s.view ?? '',
        onChanged: (v) => s.show(v.isEmpty ? null : v),
      ),
    );
  }
}

/// A quiet icon next to a title (search, view options).
class QuietIcon extends StatelessWidget {
  const QuietIcon(this.icon, {super.key, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 22, color: context.shop.label),
      );
}

/// Under the account: «المالك · فرع العليا، فرع الملز».
String branchLine(BranchStore s, Role role) {
  final locked = s.lockedTo;
  return '${role.labelAr} · ${locked == null ? BranchStore.names.values.join(tr('، ')) : BranchStore.names[locked]}';
}
