import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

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

  @override
  void dispose() {
    for (final c in _ctls.values) {
      c.dispose();
    }
    super.dispose();
  }

  // Keyed by day + whether a saved close exists, so switching day (or the saved close
  // arriving after the stream loads) shows the right counted values instead of stale ones.
  String _ck(String key, CashClose? prev) => '$_date|${prev == null ? 'new' : 'saved'}|$key';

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
    final prev = ref.watch(closeOfDayProvider(_date)).value;
    final hidden = ref.watch(numbersMaskedProvider);
    return SubPage(
      title: tr('إغلاق الصندوق اليومي'),
      child: Builder(
        builder: (context) {
          final expected = expectedByBucket(day, dayDebts, out);
          final shown = visibleBuckets(expected, saudi: LocalCur.saudi);
          final total = day.where((s) => s.counts).fold<double>(0, (a, s) => a + s.receivedUsd);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DateField(label: tr('اليوم'), value: _date, onChanged: _setDate, last: DateTime.parse(ref.watch(todayProvider))),
                    Text(tr('{0} · {1} عملية · المجموع {2}', [dayNameAr(_date), fCount(day.length), LocalCur.money(total)]), style: TextStyle(fontSize: 13, color: c.primaryPress, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(tx('المفروض لكل طريقة دفع وعملة (من دفعات مبيعات اليوم ودفعات السداد، بعد خصم الباقي للزبون والمشتريات والمصاريف)', 'المتوقع لكل طريقة دفع وعملة (من دفعات مبيعات اليوم ودفعات السداد، بعد خصم المبلغ المُعاد للعميل والمشتريات والمصروفات)'), style: TextStyle(fontSize: 13, color: c.label)),
                  ],
                ),
              ),
              if (hidden)
                const HiddenDataCard()
              else
              ShopCard(
                child: Column(
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0) Divider(color: c.line, height: 20),
                      _BucketRow(
                        key: ValueKey('${_date}_${prev == null ? 'new' : 'saved'}_${shown[i].key}'),
                        bucket: shown[i],
                        expected: expected[shown[i].key] ?? 0,
                        controller: _ctl(shown[i].key, prev),
                      ),
                    ],
                  ],
                ),
              ),
              PillButton(prev != null && !hidden ? tr('تحديث الإغلاق') : tr('إغلاق الصندوق'), block: true, onPressed: () => _save(expected, prev)),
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
            Text(expText, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w700, color: c.value)),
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
