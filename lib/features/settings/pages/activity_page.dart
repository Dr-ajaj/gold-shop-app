import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart' show HiddenDataCard, maskDigits;
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/activity_logic.dart';
import '../domain/dates.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';

/// سجل النشاط: filterable list of who did what.
class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  /// `null` = الكل; login/logout share one chip.
  Set<ActivityAction>? _actions;
  String? _who;

  static const _chips = <(String, Set<ActivityAction>?, String)>[
    ('الكل', null, 'fAll'),
    ('إضافة', {ActivityAction.add}, 'fAdd'),
    ('تعديل', {ActivityAction.edit}, 'fEdit'),
    ('حذف', {ActivityAction.delete}, 'fDel'),
    ('دخول وخروج', {ActivityAction.login, ActivityAction.logout}, 'fSessions'),
  ];

  bool _same(Set<ActivityAction>? a, Set<ActivityAction>? b) =>
      (a == null && b == null) || (a != null && b != null && a.length == b.length && a.containsAll(b));

  String _when(DateTime d) => '${ymdOf(d)} ${hmOf(d)}';

  bool _busy = false;

  Future<void> _restore(String id) async {
    if (_busy) return;
    _busy = true;
    try {
      await ref.read(activityRepoProvider).restore(id);
      // Read the log again: the line of the return removes the button.
      ref.invalidate(activityLogProvider);
      if (mounted) showToast(context, 'تم الإرجاع');
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(activityLogProvider).value ?? const <ActivityEntry>[];
    final list = filterActivity(all, actions: _actions, who: _who);
    final hidden = ref.watch(numbersMaskedProvider);
    // «إرجاع» is the owner's.
    final restorable = ref.watch(currentRoleProvider) == Role.owner ? restorableEntries(all, ref.watch(clockProvider).now()) : const <String>{};
    final people = hidden ? const <String>[] : activityPeople(all);
    Widget chip(String label, bool on, VoidCallback tap, {Key? k}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        key: k,
        label: Text(label),
        selected: on,
        onSelected: (_) => tap(),
        showCheckmark: false,
        selectedColor: c.value,
        backgroundColor: c.card,
        side: BorderSide(color: c.line, width: .5),
        labelStyle: TextStyle(fontSize: 13, color: on ? const Color(0xFFF7F3ED) : c.value),
        shape: const StadiumBorder(),
      ),
    );
    return SubPage(
      backLabel: 'الموظفون',
      title: 'سجل النشاط',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (label, set, key) in _chips) chip(label, _same(_actions, set), () => setState(() => _actions = set), k: ValueKey(key)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (people.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  chip('كل الأشخاص', _who == null, () => setState(() => _who = null)),
                  for (final p in people) chip(p, _who == p, () => setState(() => _who = _who == p ? null : p)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          if (hidden)
            const HiddenDataCard()
          else
          ShopCard(
            child: list.isEmpty
                ? Padding(padding: const EdgeInsets.all(10), child: Center(child: Text(tx('لا يوجد نشاط', 'لا يوجد نشاط'), style: TextStyle(color: c.label))))
                : Column(children: [for (var i = 0; i < list.length; i++) _LogLine(entry: list[i], when: _when(list[i].at), first: i == 0, onRestore: restorable.contains(list[i].id) ? () => _restore(list[i].id) : null)]),
          ),
        ],
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({required this.entry, required this.when, required this.first, this.onRestore});
  final ActivityEntry entry;
  final String when;
  final bool first;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final (bg, fg) = switch (entry.action) {
      ActivityAction.add => (const Color(0xFFE5EAD9), c.ok),
      ActivityAction.edit => (c.soft, c.value),
      ActivityAction.delete => (const Color(0xFFF3E3D6), c.danger),
      _ => (c.soft, c.label),
    };
    final glyph = switch (entry.action) {
      ActivityAction.add => '+',
      ActivityAction.edit => '✎',
      ActivityAction.delete => '−',
      ActivityAction.login => '↩',
      ActivityAction.logout => '↪',
    };
    final verb = switch (entry.action) {
      ActivityAction.add => 'أضاف',
      ActivityAction.edit => 'عدّل',
      ActivityAction.delete => 'حذف',
      ActivityAction.login => tx('سجّل دخول', 'سجّل الدخول'),
      ActivityAction.logout => tx('سجّل خروج', 'سجّل الخروج'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: first ? null : Border(top: BorderSide(color: c.line, width: .5))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
            child: Text(glyph, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: entry.who, style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: ' $verb${entry.summary.isEmpty ? '' : ' · ${maskDigits(entry.summary)}'}'),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
                Row(
                  children: [
                    Text(when, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: c.label)),
                    const Spacer(),
                    if (onRestore != null)
                      OutlinedButton(
                        key: ValueKey('restore_${entry.id}'),
                        onPressed: onRestore,
                        style: OutlinedButton.styleFrom(foregroundColor: c.value, side: BorderSide(color: c.line), shape: const StadiumBorder(), minimumSize: const Size(64, 26), padding: const EdgeInsets.symmetric(horizontal: 14), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        child: const Text('إرجاع', style: TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
