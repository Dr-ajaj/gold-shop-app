import 'package:gold_shop_app/core/layout/direction.dart';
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

  static List<(String, Set<ActivityAction>?, String)> get _chips => <(String, Set<ActivityAction>?, String)>[
    (tr('الكل'), null, 'fAll'),
    (tr('إضافة'), {ActivityAction.add}, 'fAdd'),
    (tr('تعديل'), {ActivityAction.edit}, 'fEdit'),
    (tr('حذف'), {ActivityAction.delete}, 'fDel'),
    (tr('دخول وخروج'), {ActivityAction.login, ActivityAction.logout}, 'fSessions'),
  ];

  bool _same(Set<ActivityAction>? a, Set<ActivityAction>? b) =>
      (a == null && b == null) || (a != null && b != null && a.length == b.length && a.containsAll(b));

  String _when(DateTime d) => '${ymdOf(d)} ${hmOf(d)}';

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(activityLogProvider).value ?? const <ActivityEntry>[];
    final list = filterActivity(all, actions: _actions, who: _who);
    final hidden = ref.watch(numbersMaskedProvider);
    final people = hidden ? const <String>[] : activityPeople(all);
    Widget chip(String label, bool on, VoidCallback tap, {Key? k}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ChoiceChip(
        key: k,
        label: Text(label),
        selected: on,
        onSelected: (_) => tap(),
        showCheckmark: false,
        selectedColor: c.ink,
        backgroundColor: c.card,
        side: BorderSide(color: c.line, width: .5),
        labelStyle: TextStyle(fontSize: 13, color: on ? c.onInk : c.value),
        shape: const StadiumBorder(),
      ),
    );
    return SubPage(
      backLabel: tr('الموظفون'),
      title: tr('سجل النشاط'),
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
                  chip(tr('كل الأشخاص'), _who == null, () => setState(() => _who = null)),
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
                : Column(children: [for (var i = 0; i < list.length; i++) _LogLine(entry: list[i], when: _when(list[i].at), first: i == 0)]),
          ),
        ],
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  const _LogLine({required this.entry, required this.when, required this.first});
  final ActivityEntry entry;
  final String when;
  final bool first;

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
      ActivityAction.add => tr('أضاف'),
      ActivityAction.edit => tr('عدّل'),
      ActivityAction.delete => Terms.english ? 'deleted' : tr('حذف'),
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
                      TextSpan(text: entry.entity == 'support_access' ? ' · ${entry.summary}' : ' $verb${entry.summary.isEmpty ? '' : ' · ${maskDigits(entry.summary)}'}'),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14),
                ),
                Text(when, textDirection: TextDirection.ltr, textAlign: startSide, style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
