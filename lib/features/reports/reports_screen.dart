/// التقارير tab: monthly summary, 6-month chart, karat / item rankings and
/// the export card.
library;

import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/layout/adaptive.dart';
import '../../core/layout/landscape.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/widgets.dart';
import '../../data/data.dart';
import '../export/export_models.dart';
import '../export/export_service.dart';
import 'export_card.dart';
import 'month_chart.dart';
import 'report_stats.dart';

/// Month shown (`yyyy-mm`); defaults to the current month.
class ReportMonth extends Notifier<String> {
  @override
  String build() {
    // New month: follow it only if the user was still on the old current month.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev != null && state == prev.substring(0, 7)) state = next.substring(0, 7);
    });
    return ref.read(todayProvider).substring(0, 7);
  }

  void set(String ym) => state = ym;
}

final reportMonthProvider = NotifierProvider<ReportMonth, String>(ReportMonth.new);

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(exportDataProvider);
    final ym = ref.watch(reportMonthProvider);
    final cur = ref.watch(todayProvider).substring(0, 7);
    final desktop = isDesktopLayout(context);
    ref.watch(landscapeProvider);
    if (isPhoneLandscape(context)) {
      return SafeArea(
        bottom: false,
        child: data.when(
          data: (d) => _Body(data: d, ym: ym, cur: cur, landscape: true),
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text(tr('تعذّر تحميل البيانات'))),
        ),
      );
    }
    Widget list(double side) => ListView(
      padding: EdgeInsets.fromLTRB(side, 0, side, 28),
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(2, desktop ? 22 : 14, 2, 14),
          child: Text(tr('التقارير'), style: Theme.of(context).textTheme.headlineLarge),
        ),
        const BranchPicker(),
        data.when(
          data: (d) => _Body(data: d, ym: ym, cur: cur, desktop: desktop),
          loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Padding(padding: EdgeInsets.all(24), child: Text(tr('تعذّر تحميل البيانات'))),
        ),
        ExportCard(initialFrom: '$ym-01'),
      ],
    );
    return SafeArea(
      bottom: false,
      // Desktop: centred column of [desktopPageWidth], cards in two columns.
      child: desktop
          ? LayoutBuilder(builder: (context, k) => list(((k.maxWidth - desktopPageWidth) / 2).clamp(24.0, double.infinity)))
          : list(16),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({this.title, required this.child});
  final String? title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(title!, style: Theme.of(context).textTheme.titleMedium)),
          child,
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.data, required this.ym, required this.cur, this.desktop = false, this.landscape = false});
  final ExportData data;
  final String ym, cur;
  final bool desktop, landscape;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final r = monthReport(data, ym);
    final t = r.totals, cmp = r.compare;
    final months = lastSixMonths(data, ym);
    void go(String m) => ref.read(reportMonthProvider.notifier).set(m);
    Widget nav(IconData i, String tip, String target, bool on) => RoundIconButton(icon: i, tooltip: tip, onPressed: on ? () => go(target) : null);
    Color neg(double v) => v < 0 ? c.danger : c.value;
    Widget rank(String name, String sub, double frac, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(TextSpan(text: name, children: [TextSpan(text: ' · $sub', style: TextStyle(fontSize: 12, color: c.label))]), style: const TextStyle(fontSize: 14)),
          ),
          Expanded(
            flex: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(value: NumMask.on ? 0 : frac.clamp(0, 1).toDouble(), minHeight: 8, color: c.primary, backgroundColor: c.soft),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(width: 78, child: NumText(value, size: 14, weight: FontWeight.w500, align: endSide)),
        ],
      ),
    );
    final mw = r.karats.fold(0.01, (a, k) => k.totals.weight > a ? k.totals.weight : a);
    final mi = r.items.fold(0.0001, (a, k) => k.totals.net.abs() > a ? k.totals.net.abs() : a);
    final summary = _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              nav(Icons.chevron_left, tr('الشهر السابق'), ymShift(ym, -1), true),
              Expanded(child: Center(child: Text(monthLabel(ym), style: TextStyle(fontWeight: FontWeight.w700, color: c.value)))),
              nav(Icons.chevron_right, tr('الشهر التالي'), ymShift(ym, 1), ym.compareTo(cur) < 0),
            ],
          ),
          if (ym != cur) Padding(padding: const EdgeInsets.only(top: 10), child: PillButton(label: tr('الشهر الحالي'), expand: true, onPressed: () => go(cur))),
          const SizedBox(height: 12),
          StatGrid(
            wide: const {0, 3, 4},
            children: [
              StatCard(
                label: tx('صافي الربح (غرام)', 'صافي الربح (جرام)'),
                value: f4(t.net),
                unit: tx('غ', 'جم'),
                valueColor: neg(t.net),
                reading: tx('${fCount(t.count)} عملية بيع · الوزن ${fw(t.weight)} غ', tr('{0} عملية بيع · الوزن {1} جم', [fCount(t.count), fw(t.weight)])),
              ),
              StatCard(label: tr('الربح الإجمالي {0}', [LocalCur.sym]), value: LocalCur.n2(t.profit), valueColor: neg(t.profit)),
              StatCard(label: tx('المصاريف ${LocalCur.sym}', tr('المصروفات {0}', [LocalCur.sym])), value: '- ${LocalCur.n2(r.expenses)}', valueColor: c.danger),
              StatCard(
                label: tx('الربح بعد خصم المصاريف ${LocalCur.sym}', tr('الربح بعد خصم المصروفات {0}', [LocalCur.sym])),
                value: LocalCur.n2(r.profitAfterExpenses),
                valueColor: neg(r.profitAfterExpenses),
                reading: tx('الربح الإجمالي ${LocalCur.sym} ناقص مصاريف الشهر — للاطلاع فقط، ولا يؤثر في صافي الغرامات', tr('الربح الإجمالي {0} ناقص مصروفات الشهر — للاطلاع فقط، ولا يؤثر في صافي الجرامات', [LocalCur.sym])),
              ),
              StatCard(
                label: tx('الربح الإضافي من فرق التعويض (غرام)', 'الربح الإضافي من فرق التعويض (جرام)'),
                value: sg(cmp.extra),
                reading:
                    tx('مشتريات ${f4(cmp.boughtW)} غ · مبيعات ${f4(cmp.soldW)} غ · متوسط الشراء ${cmp.avg == null ? '—' : LocalCur.n4(cmp.avg)} ${LocalCur.sym}', tr('مشتريات {0} جم · مبيعات {1} جم · متوسط الشراء {2} {3}', [f4(cmp.boughtW), f4(cmp.soldW), cmp.avg == null ? '—' : LocalCur.n4(cmp.avg), LocalCur.sym])),
              ),
            ],
          ),
        ],
      ),
    );
    final chart = _Card(
      title: tx('صافي الربح الشهري (غرام)', 'صافي الربح الشهري (جرام)'),
      child: Column(
        children: [
          MonthChart(months: months, selected: ym, onSelect: go),
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(tx('اضغط على أي شهر لتشوف تفاصيله', 'اضغط على أي شهر لعرض تفاصيله'), style: TextStyle(fontSize: 13, color: c.label))),
        ],
      ),
    );
    final hidden = ref.watch(numbersMaskedProvider);
    final karats = _Card(
      title: tr('حسب العيار'),
      child: hidden
          ? const HiddenDataCard(plain: true)
          : r.karats.isEmpty
          ? Center(child: Text(tx('لا توجد مبيعات في هذا الشهر', 'لا توجد مبيعات في هذا الشهر'), style: TextStyle(color: c.label)))
          : Column(
              children: [
                for (final k in r.karats)
                  rank(tr('عيار {0}', [k.karat]), tx('${fCount(k.totals.count)} عملية · صافي ${f4(k.totals.net)} غ', tr('{0} عملية · صافي {1} جم', [fCount(k.totals.count), f4(k.totals.net)])), k.totals.weight / mw, tx('${fw(k.totals.weight)} غ', tr('{0} جم', [fw(k.totals.weight)]))),
              ],
            ),
    );
    final items = _Card(
      title: tr('أكثر القطع مبيعاً'),
      child: hidden
          ? const HiddenDataCard(plain: true)
          : r.items.isEmpty
          ? Center(child: Text(tx('لا توجد مبيعات في هذا الشهر', 'لا توجد مبيعات في هذا الشهر'), style: TextStyle(color: c.label)))
          : Column(
              children: [
                for (final i in r.items) rank(i.name, '${fCount(i.totals.count)} ×', i.totals.net.abs() / mi, tx('${f4(i.totals.net)} غ', tr('{0} جم', [f4(i.totals.net)]))),
              ],
            ),
    );
    if (landscape) {
      return LandPanes(
        start: [Padding(padding: const EdgeInsets.fromLTRB(2, 0, 2, 10), child: Text(tr('التقارير'), style: Theme.of(context).textTheme.headlineLarge)), const BranchPicker(), summary],
        end: [chart, karats, items, ExportCard(initialFrom: '$ym-01')],
      );
    }
    if (desktop) {
      Widget pair(Widget a, Widget b) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: a), const SizedBox(width: 16), Expanded(child: b)],
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [pair(summary, chart), pair(karats, items)]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [summary, chart, karats, items]);
  }
}
