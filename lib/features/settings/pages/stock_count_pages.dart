import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/export/export_assets.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/export/pdf_report.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/kit.dart';

/// «الجرد»، «تقرير الفروقات» and «سجل الحركة» of the sample account. Grams per
/// karat; a count never changes the stock or the calculation.
void openStockPage(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

String _day(DateTime d) => '${d.day} ${monthsAr[d.month - 1]} ${d.year}';

int _cg(double g) => (g * 100).round();

String _signed(double g) => '${g > 0 ? '+' : '−'}${f2(g.abs())}';

({String text, Color? color}) _difference(ShopColors c, double book, double actual) {
  final cg = _cg(actual) - _cg(book);
  if (cg == 0) return (text: 'مطابق ✓', color: null);
  return (text: ltr('${_signed(cg / 100)} جم'), color: cg < 0 ? c.danger : c.ok);
}

class StockCountPage extends ConsumerStatefulWidget {
  const StockCountPage({super.key});

  @override
  ConsumerState<StockCountPage> createState() => _StockCountPageState();
}

class _StockCountPageState extends ConsumerState<StockCountPage> {
  final _fields = {for (final k in karats) k: TextEditingController()};
  String? _branch;

  @override
  void dispose() {
    for (final f in _fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  /// Weighed grams of one karat; null = empty or not a weight.
  double? _actual(int k) {
    final t = _fields[k]!.text.trim();
    if (t.isEmpty) return null;
    final v = parseNum(t);
    return v.isFinite && v >= 0 ? v : null;
  }

  void _save(BranchStore s, String branch) {
    final actual = <int, double>{};
    for (final k in karats) {
      final book = s.stockOf(branch, k);
      final typed = _fields[k]!.text.trim().isNotEmpty;
      final v = _actual(k);
      if (v == null && (typed || _cg(book) != 0)) {
        showToast(context, 'أدخل الوزن الفعلي لعيار $k');
        return;
      }
      if (v != null && (_cg(v) != 0 || _cg(book) != 0)) actual[k] = v;
    }
    if (actual.isEmpty) return showToast(context, 'أدخل وزناً صحيحاً');
    try {
      s.saveCount(branch, actual);
    } on DataException catch (e) {
      return showToast(context, e.messageAr);
    }
    for (final f in _fields.values) {
      f.clear();
    }
    showToast(context, 'تم حفظ الجرد ✓');
    openStockPage(context, const StockReportPage());
  }

  @override
  Widget build(BuildContext context) {
    final s = watchBranches(ref);
    if (s == null) return const SubPage(title: 'الجرد', backLabel: 'المخزون', child: SizedBox.shrink());
    final c = context.shop;
    // A count is always of one branch.
    final branch = s.lockedTo ?? _branch ?? s.view ?? s.device;
    return SubPage(
      title: 'الجرد',
      backLabel: 'المخزون',
      actions: [QuietIcon(Icons.description_outlined, key: const ValueKey('reportOpen'), tooltip: 'تقرير الفروقات', onPressed: () => openStockPage(context, const StockReportPage()))],
      child: Column(
        children: [
          if (s.lockedTo == null) ...[
            Seg<String>(
              key: const ValueKey('countBranch'),
              small: true,
              options: [for (final e in BranchStore.names.entries) (e.key, e.value)],
              value: branch,
              onChanged: (v) => setState(() {
                _branch = v;
                for (final f in _fields.values) {
                  f.clear();
                }
              }),
            ),
            const SizedBox(height: 12),
          ],
          for (final k in karats)
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle('عيار $k'),
                  KvRow('الدفتري', '${f2(s.stockOf(branch, k))} جم'),
                  const SizedBox(height: 8),
                  LabeledField(label: 'الوزن الفعلي (جم)', controller: _fields[k]!, numeric: true, fieldKey: ValueKey('actual$k'), onChanged: (_) => setState(() {})),
                  if (_actual(k) case final v?)
                    KvRow('الفرق', _difference(c, s.stockOf(branch, k), v).text, bold: true, valueColor: _difference(c, s.stockOf(branch, k), v).color),
                ],
              ),
            ),
          PillButton('حفظ الجرد', key: const ValueKey('saveCount'), block: true, onPressed: () => _save(s, branch)),
        ],
      ),
    );
  }
}

class StockReportPage extends ConsumerStatefulWidget {
  const StockReportPage({super.key});

  @override
  ConsumerState<StockReportPage> createState() => _StockReportPageState();
}

class _StockReportPageState extends ConsumerState<StockReportPage> {
  String? _open;

  Future<void> _pdf(StockCount count) async {
    if (NumMask.on) return showToast(context, maskedExportNote);
    final shop = ref.read(shopConfigProvider);
    final delivery = ref.read(fileDeliveryProvider);
    try {
      final pdf = await buildStockCountPdf(count: count, branchName: BranchStore.names[count.branch]!, day: _day(count.at), shop: shop, assets: await ExportAssets.load(shop));
      final date = count.at.toIso8601String().substring(0, 10);
      final r = await delivery.deliver(bytes: pdf.bytes, filename: '${shop.shopId.replaceAll('_', '')}_count_$date.pdf', mime: 'application/pdf');
      if (mounted) showToast(context, r.message);
    } catch (e, st) {
      debugPrint('count pdf failed: $e\n$st');
      if (mounted) showToast(context, 'حدث خطأ أثناء إنشاء ملف PDF');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = watchBranches(ref);
    final c = context.shop;
    final counts = [for (final x in s?.counts.reversed ?? const <StockCount>[]) if (s!.view == null || x.branch == s.view) x];
    final open = _open ?? counts.firstOrNull?.id;
    return SubPage(
      title: 'تقرير الفروقات',
      backLabel: 'رجوع',
      child: Column(
        children: [
          if (counts.isEmpty) const ShopCard(child: Text('لا يوجد جرد محفوظ')),
          for (final x in counts)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _open = x.id),
              child: ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (x.id != open)
                      KvRow('${_day(x.at)} · ${BranchStore.names[x.branch]}', x.matches ? 'مطابق ✓' : 'يوجد فرق')
                    else ...[
                      CardTitle(_day(x.at), trailing: x.by.isEmpty ? null : TagPill(x.by)),
                      KvRow('الفرع', BranchStore.names[x.branch]!),
                      for (final l in x.lines) ...[
                        KvRow('عيار ${l.karat}', _difference(c, l.book, l.actual).text, bold: true, valueColor: _difference(c, l.book, l.actual).color),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text('الدفتري ${f2(l.book)} · الفعلي ${f2(l.actual)}', style: TextStyle(fontSize: 12, color: c.label)),
                        ),
                      ],
                      PillButton('تنزيل PDF', key: const ValueKey('countPdf'), kind: BtnKind.ghost, size: BtnSize.sm, block: true, onPressed: () => _pdf(x)),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _title(Movement m) => switch (m.kind) {
      MovementKind.sale => 'بيع',
      MovementKind.saleReturn => 'مرتجع',
      MovementKind.saleDeleted => 'حذف بيع',
      MovementKind.purchase => 'شراء',
      MovementKind.purchaseDeleted => 'حذف شراء',
      MovementKind.sent => 'نقل إلى ${BranchStore.names[m.other]}',
      MovementKind.received => 'استلام من ${BranchStore.names[m.other]}',
      MovementKind.opening => 'تعديل الرصيد الافتتاحي',
    };

class StockLogPage extends ConsumerStatefulWidget {
  const StockLogPage({super.key});

  @override
  ConsumerState<StockLogPage> createState() => _StockLogPageState();
}

class _StockLogPageState extends ConsumerState<StockLogPage> {
  int _karat = 0;

  @override
  Widget build(BuildContext context) {
    final s = watchBranches(ref);
    final c = context.shop;
    final rows = [for (final m in s?.movements(s.view) ?? const <Movement>[]) if (_karat == 0 || m.karat == _karat) m];
    String two(int n) => n.toString().padLeft(2, '0');
    return SubPage(
      title: 'سجل الحركة',
      backLabel: 'المخزون',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BranchPicker(),
          Seg<int>(
            key: const ValueKey('logKarat'),
            small: true,
            options: [(0, 'الكل'), for (final k in karats) (k, '$k')],
            value: _karat,
            onChanged: (v) => setState(() => _karat = v),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty) const ShopCard(child: Text('لا توجد حركة')),
          for (final m in rows)
            ShopCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_title(m), style: TextStyle(color: c.value, fontWeight: FontWeight.w700)),
                        Text(['عيار ${m.karat}', if (m.by.isNotEmpty) m.by].join(' · '), style: TextStyle(fontSize: 12, color: c.label)),
                        Text(m.timed ? '${_day(m.at)} ${two(m.at.hour)}:${two(m.at.minute)}' : _day(m.at), style: TextStyle(fontSize: 12, color: c.label)),
                      ],
                    ),
                  ),
                  Text('${_signed(m.grams)} g', textDirection: TextDirection.ltr, style: numberStyle(c, size: 15).copyWith(color: m.grams < 0 ? c.danger : c.ok)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
