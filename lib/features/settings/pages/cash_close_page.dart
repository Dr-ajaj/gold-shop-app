import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/features/workshop/workshop_books.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart';

import '../domain/cash_logic.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';

/// إغلاق الصندوق اليومي: expected per method & currency vs. counted.
class CashClosePage extends ConsumerStatefulWidget {
  const CashClosePage({super.key});

  @override
  ConsumerState<CashClosePage> createState() => _CashClosePageState();
}

class _CashClosePageState extends ConsumerState<CashClosePage> {
  late String _date = ref.read(todayProvider);
  final _ctls = <String, TextEditingController>{};
  bool _busy = false;
  BranchStore? _branches;

  @override
  void dispose() {
    for (final c in _ctls.values) {
      c.dispose();
    }
    super.dispose();
  }

  // Keyed by branch, day + whether a saved close exists, so switching day (or the saved close
  // arriving after the stream loads) shows the right counted values instead of stale ones.
  String _ck(String key, CashClose? prev) => '${_branches?.view}|$_date|${prev == null ? 'new' : 'saved'}|$key';

  TextEditingController _ctl(String key, CashClose? prev) => _ctls.putIfAbsent(_ck(key, prev), () {
    final v = prev?.counted[key];
    return TextEditingController(text: v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString()));
  });

  void _setDate(String d) => setState(() => _date = d);

  Future<void> _save(Map<String, double> expected, CashClose? prev) async {
    if (refuseHiddenWrite(context)) return;
    final counted = <String, double>{};
    for (final b in visibleBuckets(expected, saudi: LocalCur.saudi)) {
      final v = parseNum(_ctls[_ck(b.key, prev)]?.text ?? '');
      if (v.isFinite) counted[b.key] = v;
    }
    if (counted.isEmpty) {
      showToast(context, tx('أدخل المعدود', 'أدخل المبلغ المعدود'));
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      // One close per day: closing again changes the one already there.
      await ref.read(cashClosesRepoProvider).add(
        prev == null
            ? CashClose.create(date: _date, expected: expected, counted: counted)
            : CashClose(id: prev.id, date: _date, expected: expected, counted: counted, note: prev.note),
      );
      if (mounted) showToast(context, tr('تم الإغلاق ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    // New day while open: follow it only if the date was still the old today.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev != null && _date == prev) _setDate(next);
    });
    final day = ref.watch(salesOfDayProvider(_date)).value ?? const <Sale>[];
    final dayDebts = ref.watch(debtPaymentsOfDayProvider(_date)).value ?? const <DebtPayment>[];
    final out = (
      purchases: ref.watch(purchasesOfDayProvider(_date)).value ?? const <Purchase>[],
      scrap: ref.watch(scrapOfDayProvider(_date)).value ?? const <ScrapPurchase>[],
      expenses: ref.watch(expensesOfDayProvider(_date)).value ?? const <Expense>[],
    );
    final closes = ref.watch(closesOfDayProvider(_date)).value ?? const <CashClose>[];
    final branches = _branches = watchBranches(ref);
    final all = branches != null && branches.view == null;
    final prev = all ? null : closes.firstOrNull;
    final hidden = ref.watch(numbersMaskedProvider);
    // The Saudi base: order money and cash wages go through the drawer too.
    final books = HomeShop.saudi;
    final orders = books ? [...?ref.watch(shopOrdersProvider(OrderKind.custom)).value, ...?ref.watch(shopOrdersProvider(OrderKind.repair)).value] : const <ShopOrder>[];
    final moves = books ? ref.watch(workshopMovesProvider).value ?? const <WorkshopMove>[] : const <WorkshopMove>[];
    final tools = toolsCashOfDay(_date, orders: orders, daySales: day, moves: moves);
    return SubPage(
      title: tr('إغلاق الصندوق اليومي'),
      child: Builder(
        builder: (context) {
          final expected = expectedByBucket(day, dayDebts, out, tools);
          final shown = visibleBuckets(expected, saudi: LocalCur.saudi);
          final total = day.where((s) => s.counts).fold<double>(0, (a, s) => a + s.receivedUsd);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BranchPicker(),
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DateField(label: tr('اليوم'), value: _date, onChanged: _setDate, last: DateTime.parse(ref.watch(todayProvider))),
                    LiraText(tr('{0} · {1} عملية · المجموع {2}', [dayNameAr(_date), fCount(day.length), LocalCur.money(total)]), style: TextStyle(fontSize: 13, color: c.primaryPress, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(tx('المفروض لكل طريقة دفع وعملة (من دفعات مبيعات اليوم ودفعات السداد، بعد خصم الباقي للزبون والمشتريات والمصاريف)', 'المتوقع لكل طريقة دفع وعملة (من دفعات مبيعات اليوم ودفعات السداد، بعد خصم المبلغ المُعاد للعميل والمشتريات والمصروفات)'), style: TextStyle(fontSize: 13, color: c.label)),
                  ],
                ),
              ),
              if (!hidden && !tools.isEmpty) _ToolsCard(tools),
              if (hidden)
                const HiddenDataCard()
              else if (all)
                ..._together(context, branches, expected, shown, closes, (id) {
                  bool mine(String x) => branches.of(x) == id;
                  return expectedByBucket(day.where((s) => mine(s.id)), dayDebts.where((p) => mine(p.customerId)), (
                    purchases: out.purchases.where((x) => mine(x.id)),
                    scrap: out.scrap.where((x) => mine(x.id)),
                    expenses: out.expenses.where((x) => mine(x.id)),
                  ), toolsCashOfDay(_date, orders: orders.where((o) => mine(o.id)), daySales: day.where((s) => mine(s.id)), moves: moves.where((m) => mine(m.workshopId))));
                })
              else
              ShopCard(
                child: Column(
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0) Divider(color: c.line, height: 20),
                      _BucketRow(
                        key: ValueKey('${branches?.view}_${_date}_${prev == null ? 'new' : 'saved'}_${shown[i].key}'),
                        bucket: shown[i],
                        expected: expected[shown[i].key] ?? 0,
                        controller: _ctl(shown[i].key, prev),
                      ),
                    ],
                  ],
                ),
              ),
              if (!all) PillButton(prev != null && !hidden ? tr('تحديث الإغلاق') : tr('إغلاق الصندوق'), block: true, onPressed: () => _save(expected, prev)),
              if (prev != null && !hidden)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(tx('أُغلق الصندوق ${prev.createdAt == null ? prev.date : '${prev.date} ${prev.createdAt!.hour.toString().padLeft(2, '0')}:${prev.createdAt!.minute.toString().padLeft(2, '0')}'}', tr('تم إغلاق الصندوق {0}', [prev.createdAt == null ? prev.date : '${prev.date} ${prev.createdAt!.hour.toString().padLeft(2, '0')}:${prev.createdAt!.minute.toString().padLeft(2, '0')}'])), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Every branch's drawer at once: what should be there, what was counted once
/// all of them are closed, and how each one stands. Closing is done branch by
/// branch.
List<Widget> _together(
  BuildContext context,
  BranchStore s,
  Map<String, double> expected,
  List<CashBucket> shown,
  List<CashClose> closes,
  Map<String, double> Function(String branch) expectedOf,
) {
  final c = context.shop;
  String money(double v, CashBucket b) => b.isSyp ? liraText(v, LiraMode.newLira) : '${ltr(f2(v))} ${b.unit}';
  /// «كاش (ريال): ناقص 20.00» for every drawer of one close that is off.
  List<String> off(CashClose x, Map<String, double> should) => [
    for (final b in shown)
      if (x.counted[b.key] case final v? when !isBalanced(cashDiff(v, should[b.key] ?? 0)))
        '${b.label}: ${tr(cashDiff(v, should[b.key] ?? 0) < 0 ? 'ناقص {0}' : 'زائد {0}', [b.isSyp ? fmtL(cashDiff(v, should[b.key] ?? 0).abs()) : f2(cashDiff(v, should[b.key] ?? 0).abs())])}',
  ];
  final close = {for (final id in s.names.keys) id: closes.where((x) => s.of(x.id) == id).firstOrNull};
  final allClosed = close.values.every((x) => x != null);
  return [
    ShopCard(
      key: const ValueKey('cashTogether'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, b) in shown.indexed) ...[
            if (i > 0) Divider(color: c.line, height: 20),
            KvRow(b.label, money(expected[b.key] ?? 0, b), bold: true),
            if (allClosed) ...[
              KvRow(tr('المعدود {0}', [b.unit]), money(close.values.fold(0, (a, x) => a + (x!.counted[b.key] ?? 0)), b)),
              KvRow(tr('الفرق'), ltr(diffText(close.values.fold<double>(0, (a, x) => a + (x!.counted[b.key] ?? 0)) - (expected[b.key] ?? 0), syp: b.isSyp))),
            ],
          ],
        ],
      ),
    ),
    ShopCard(
      key: const ValueKey('cashBranches'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(tr('صندوق كل فرع')),
          for (final e in s.names.entries)
            InkWell(
              key: ValueKey('cashOf_${e.key}'),
              onTap: () => s.show(e.key),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(e.value, style: TextStyle(fontWeight: FontWeight.w700, color: c.value))),
                    Expanded(
                      flex: 2,
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: switch (close[e.key]) {
                          null => TagPill(tr('لم يُغلق')),
                          final x => switch (off(x, expectedOf(e.key))) {
                            [] => TagPill(tr('مطابق ✓'), kind: TagKind.paid),
                            final l => TagPill(l.join('\n'), kind: TagKind.debt),
                          },
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Text(tr('اضغط على الفرع لإغلاق صندوقه'), textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: c.label)),
        ],
      ),
    ),
  ];
}

/// The day's workshop money (the Saudi base), all in the cash drawer.
class _ToolsCard extends StatelessWidget {
  const _ToolsCard(this.t);
  final ToolsCash t;

  @override
  Widget build(BuildContext context) {
    String m(double usd, String sign) => ltr('$sign${LocalCur.money(usd)}');
    return ShopCard(
      key: const ValueKey('cashTools'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(tr('الورشة والطلبات (كاش)')),
          if (t.advancesIn != 0) KvRow(tr('مدفوع مقدماً على طلبات اليوم'), m(t.advancesIn, '+ ')),
          if (t.repairsPaid != 0) KvRow(tx('تحصيل تصليحات عند التسليم', 'تحصيل إصلاحات عند التسليم'), m(t.repairsPaid, '+ ')),
          if (t.advancesApplied != 0) KvRow(tr('مدفوع مقدماً من قبل (داخل بيع تسليم اليوم)'), m(t.advancesApplied, '− ')),
          if (t.wagesOut != 0) KvRow(tr('أجور الورشة المدفوعة'), m(t.wagesOut, '− ')),
        ],
      ),
    );
  }
}

class _BucketRow extends StatefulWidget {
  const _BucketRow({super.key, required this.bucket, required this.expected, required this.controller});
  final CashBucket bucket;
  final double expected;
  final TextEditingController controller;

  @override
  State<_BucketRow> createState() => _BucketRowState();
}

class _BucketRowState extends State<_BucketRow> {
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final b = widget.bucket;
    final v = parseNum(widget.controller.text);
    final hasCount = v.isFinite;
    final diff = hasCount ? cashDiff(v, widget.expected) : null;
    final expText = b.isSyp ? liraText(widget.expected, LiraMode.newLira) : '${f2(widget.expected)} ${b.unit}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(b.label, style: TextStyle(fontWeight: FontWeight.w700, color: c.value))),
            const SizedBox(width: 8),
            LiraText(expText, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w700, color: c.value)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: LabeledField(
                label: tr('المعدود {0}', [b.unit]),
                controller: widget.controller,
                numeric: true,
                hint: '0',
                fieldKey: ValueKey('count_${b.key}'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: HeroValue(
                  label: tr('الفرق'),
                  size: 20,
                  value: diff == null ? '—' : diffText(diff, syp: b.isSyp),
                  negative: diff != null && diff < -0.004,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
