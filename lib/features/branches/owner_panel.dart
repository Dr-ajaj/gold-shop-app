import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/widgets.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/export/export_service.dart';
import 'package:gold_shop_app/features/reports/report_stats.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart' show reportMonthProvider;
import 'package:gold_shop_app/features/diamond/diamond_page.dart' show DiamondPage;
import 'package:gold_shop_app/features/settings/widgets/kit.dart' show KvRow, SubPage;
import 'package:material_ui/material_ui.dart';

/// «لوحة المالك»: the month of every branch together or of one, by branch and
/// by employee, and what each branch holds now. Same figures as «التقارير».
class OwnerPanelPage extends ConsumerWidget {
  const OwnerPanelPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    ref.watch(branchTickProvider);
    final store = ref.watch(branchStoreProvider), branches = ref.watch(branchesProvider) != null;
    // The comparison comes with the branches; the rest is the panel's own.
    final panel = ref.watch(featureOpenProvider(Features.ownerPanel));
    final title = panel ? tr('لوحة المالك') : tr('مقارنة الأداء');
    if (store == null || !store.isOwner || !(panel || branches)) return SubPage(title: title, child: const SizedBox.shrink());
    final ym = ref.watch(reportMonthProvider);
    final cur = ref.watch(todayProvider).substring(0, 7);
    final hidden = ref.watch(numbersMaskedProvider);
    void go(int by) => ref.read(reportMonthProvider.notifier).set(ymShift(ym, by));
    final sales = [
      for (final s in ref.watch(exportDataProvider).value?.sales ?? const <Sale>[])
        if (s.date.startsWith(ym) && store.visible(s.id)) s,
    ];
    final t = _sum(sales);
    final byBranch = {for (final e in store.names.entries) e.value: [for (final s in sales) if (store.of(s.id) == e.key) s]};
    final byStaff = <String, List<Sale>>{};
    for (final s in sales) {
      final name = store.who(s.createdBy, s.createdByEmail);
      (byStaff[name.isEmpty ? tr('غير محدد') : name] ??= []).add(s);
    }
    Widget label(String text, String? sub) => Text.rich(
      TextSpan(text: text, children: [if (sub != null) TextSpan(text: ' · $sub', style: TextStyle(fontSize: 12, color: c.label))]),
      style: const TextStyle(fontSize: 14),
    );
    List<Widget> ranks(Map<String, List<Sale>> by) {
      if (hidden) return const [HiddenDataCard(plain: true)];
      if (sales.isEmpty) return [Center(child: Text(tr('لا توجد مبيعات في هذا الشهر'), style: TextStyle(color: c.label)))];
      final rows = [for (final e in by.entries) (e.key, _sum(e.value))]..sort((x, y) => y.$2.net.compareTo(x.$2.net));
      final top = rows.fold(.0001, (a, r) => r.$2.net.abs() > a ? r.$2.net.abs() : a);
      return [
        for (final (name, x) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(child: label(name, tr('{0} عملية', [fCount(x.count)]))),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(value: (x.net.abs() / top).clamp(0, 1).toDouble(), minHeight: 8, color: x.net < 0 ? c.danger : c.primary, backgroundColor: c.soft),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(width: 86, child: NumText(tr('{0} جم', [f4(x.net)]), size: 14, weight: FontWeight.w500, align: endSide)),
              ],
            ),
          ),
      ];
    }

    final all = store.view == null;
    final stock = [
      for (final id in !branches ? [store.main] : all ? store.names.keys : [store.view!])
        for (final k in karatsWith(ref.watch(karatsEnabledProvider) ?? const {}))
          if (store.stockOf(id, k) case final g when g != 0) (id, k, g),
    ];
    // What each branch spent this month.
    final spent = <String, double>{};
    for (final e in ref.watch(exportDataProvider).value?.expenses ?? const <Expense>[]) {
      if (e.date.startsWith(ym)) spent[store.of(e.id)] = (spent[store.of(e.id)] ?? 0) + e.amountUsd;
    }
    return DiamondPage(
      title: title,
      start: [
          if (branches) const BranchPicker(),
          Row(
            children: [
              RoundIconButton(icon: Icons.chevron_left, tooltip: tr('الشهر السابق'), onPressed: () => go(-1)),
              Expanded(child: Center(child: Text(monthLabel(ym), style: TextStyle(fontWeight: FontWeight.w700, color: c.value)))),
              RoundIconButton(icon: Icons.chevron_right, tooltip: tr('الشهر التالي'), onPressed: ym.compareTo(cur) < 0 ? () => go(1) : null),
            ],
          ),
          const SizedBox(height: 12),
          if (panel) StatGrid(
            wide: const {0},
            children: [
              StatCard(label: tr('صافي الربح (جرام)'), value: f4(t.net), unit: tr('جم'), valueColor: t.net < 0 ? c.danger : c.value),
              StatCard(label: tr('المبيعات {0}', [LocalCur.sym]), value: LocalCur.n2(sales.fold<double>(0, (a, s) => a + s.receivedUsd))),
              StatCard(label: tr('عدد العمليات'), value: fCount(t.count)),
            ],
          ),
          if (panel) const SizedBox(height: 16),
          if (branches && all) _Card(tr('الأفرع'), ranks(byBranch), key: const ValueKey('ownerBranches')),
      ],
      end: [
          _Card(tr('الموظفون'), ranks(byStaff), key: const ValueKey('ownerStaff')),
          if (panel) _Card(
            tr('المخزون'),
            hidden
                ? const [HiddenDataCard(plain: true)]
                : [
                    for (final (id, k, g) in stock)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(child: label(tr('عيار {0}', [k]), branches && all ? store.names[id] : null)),
                            NumText(tr('{0} جم', [f2(g)]), size: 14, weight: FontWeight.w500),
                          ],
                        ),
                      ),
                  ],
            key: const ValueKey('ownerStock'),
          ),
          if (branches && ref.watch(featureOpenProvider(Features.expenses))) _Card(
            tr('المصروفات {0}', [LocalCur.sym]),
            hidden
                ? const [HiddenDataCard(plain: true)]
                : [
                    for (final id in all ? store.names.keys : [store.view!]) KvRow(store.names[id]!, LocalCur.n2(spent[id] ?? 0)),
                    if (all) KvRow(tr('المجموع'), LocalCur.n2(spent.values.fold<double>(0, (a, v) => a + v)), bold: true),
                  ],
            key: const ValueKey('ownerExpenses'),
          ),
      ],
    );
  }

  static SaleTotals _sum(Iterable<Sale> l) => totals(l.map((s) => s.input));
}

class _Card extends StatelessWidget {
  const _Card(this.title, this.rows, {super.key});
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ...rows,
        ],
      ),
    );
  }
}
