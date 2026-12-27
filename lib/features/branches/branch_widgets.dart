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
  const BranchPicker({super.key, this.bottom = 12, this.writes = false});
  final double bottom;

  /// The page adds records: with all branches on screen, says where they go.
  final bool writes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = watchBranches(ref);
    if (s == null || s.lockedTo != null) return const SizedBox.shrink();
    final picker = _picker(context, s);
    if (!writes || s.view != null || ref.watch(currentRoleProvider) == Role.viewer) return picker;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        picker,
        Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Text(tr('الإضافة الآن على {0}. للإضافة على فرع آخر اختره من الأعلى.', [s.names[s.writeBranch]]), key: const ValueKey('branchWrites'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: context.shop.label)),
        ),
      ],
    );
  }

  Widget _picker(BuildContext context, BranchStore s) {
    // More names than fit side by side: one button that opens the list.
    if (s.names.length > 3) {
      final c = context.shop;
      return Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Material(
          color: c.soft,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            key: const ValueKey('branchPicker'),
            borderRadius: BorderRadius.circular(999),
            onTap: () async {
              final picked = await pickBranch(context, tr('الفرع'), s.names, all: true);
              if (picked != null) s.show(picked.isEmpty ? null : picked);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                children: [
                  Icon(Icons.storefront_outlined, size: 18, color: c.label),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.names[s.view] ?? tr('كل الأفرع'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.value))),
                  Icon(Icons.expand_more_rounded, color: c.label),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Seg<String>(
        key: const ValueKey('branchPicker'),
        small: true,
        options: [('', tr('كل الأفرع')), for (final e in s.names.entries) (e.key, e.value)],
        value: s.view ?? '',
        onChanged: (v) => s.show(v.isEmpty ? null : v),
      ),
    );
  }
}

/// Asks for one of [names]; '' = all of them, null = closed.
Future<String?> pickBranch(BuildContext context, String title, Map<String, String> names, {bool all = false}) => showShopSheet<String>(
  context,
  (ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(title),
      if (all) ListTile(key: const ValueKey('pb_all'), title: Text(tr('كل الأفرع')), onTap: () => Navigator.pop(ctx, '')),
      for (final e in names.entries) ListTile(key: ValueKey('pb_${e.key}'), title: Text(e.value), onTap: () => Navigator.pop(ctx, e.key)),
    ],
  ),
);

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
  return '${role.labelAr} · ${locked == null ? s.names.values.join(tr('، ')) : s.names[locked]}';
}

/// With all branches on screen: [items] under the name of each branch that has
/// some; otherwise as they are.
List<Widget> byBranch<T>(BuildContext context, BranchStore? s, List<T> items, String Function(T) id, Widget Function(T) build) => s == null || s.view != null
    ? [for (final x in items) build(x)]
    : [
        for (final e in s.names.entries)
          if (items.any((x) => s.of(id(x)) == e.key)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              child: Text(e.value, style: TextStyle(fontWeight: FontWeight.w700, color: context.shop.label)),
            ),
            for (final x in items) if (s.of(id(x)) == e.key) build(x),
          ],
      ];
