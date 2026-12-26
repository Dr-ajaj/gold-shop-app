/// One sale (`saleCard` of the prototype) and the month view's day row.
library;

import 'package:gold_shop_app/features/export/file_delivery.dart' show deliveryText;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/features/export/invoice_image.dart';
import '../sales_providers.dart';
import 'ui.dart';

class SaleCard extends ConsumerWidget {
  const SaleCard({super.key, required this.sale, this.onEdit, this.onDelete, this.expanded = true, this.onTap});
  final Sale sale;
  final VoidCallback? onEdit, onDelete;

  /// Collapsed: header (name, tags, karat), customer + debt badge and net only.
  final bool expanded;

  /// Tap on the card (not on its buttons) — toggles [expanded] in the list.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final s = sale;
    final e = s.calc_;
    final mode = ref.watch(liraModeProvider);
    final name = s.note.isEmpty ? tr('قطعة') : s.note;
    final rate = s.rate ?? 1;
    return Semantics(
      container: true,
      label: tr('عملية بيع: {0}', [name]),
      child: HoverBuilder(
        builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          // Mouse hover only (desktop); touch screens never hover.
          color: hover ? Color.alphaBlend(c.soft.withValues(alpha: .6), c.card) : c.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.line, width: .5),
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(name, style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                ),
                const SizedBox(width: 8),
                if (s.isReturned) ...[
                  Badge2(tr('مرتجع'), key: const ValueKey('returnedTag'), bg: const Color(0xFFF3E3D6), fg: const Color(0xFF6B2E1F)),
                  const SizedBox(width: 6),
                ],
                if (s.exchangeId != null) ...[Badge2(tx('تبديل', 'استبدال')), const SizedBox(width: 6)],
                Badge2(tr('عيار {0}', [s.karat])),
              ],
            ),
            if (s.customerId != null) _CustomerLine(sale: s),
            if (expanded) ...[
            Kv(tr('الوزن'), tx('${fw(s.weight)} غ', tr('{0} جم', [fw(s.weight)]))),
            SmallText(weightWords(s.weight)),
            Kv(tr('المستلم'), DispCur.money(s.receivedUsd)),
            SmallText(tr('الدفع: {0}', [paymentsText(s.lines, rate, mode, money: LocalCur.money)])),
            Kv(tr('الربح الإجمالي {0}', [LocalCur.sym]), LocalCur.n2(e.grossUSD)),
            Kv(tx('الربح الإجمالي (غ)', 'الربح الإجمالي (جم)'), f4(e.grossGrams)),
            if (s.fee > 0) ...[
              Kv(tx('أجرة الورشة (غ/غ)', 'أجرة الورشة (جم/جم)'), NumMask.or(() => jsNum(s.fee))),
              Kv(tx('أجور الورشة الإجمالية (غ)', 'أجور الورشة الإجمالية (جم)'), '- ${f4(e.feeGrams)}'),
            ],
            ],
            HeroBox(label: tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), child: NetText(e.net)),
            if (expanded) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SendLock(child: PillButton(
                label: tr('إرسال الفاتورة'),
                kind: BtnKind.wa,
                small: true,
                semanticsLabel: tr('إرسال فاتورة {0}', [name]),
                onPressed: NumMask.on ? null : () async {
                  try {
                    final r = await shareSaleInvoice(ref, s);
                    if (context.mounted && r.path != null && !r.cancelled && (r.message.startsWith('تم الحفظ') || r.message.contains('Ctrl+V'))) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(deliveryText(r.message))));
                    }
                  } on Object catch (e) {
                    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(sendErrorText(e))));
                  }
                },
              )),
            ),
            if (onEdit != null || onDelete != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    if (onEdit != null && !s.isReturned) ...[
                      Expanded(
                        child: PillButton(
                          key: ValueKey('return_${s.id}'),
                          label: tr('مرتجع'),
                          kind: BtnKind.ghost,
                          small: true,
                          semanticsLabel: tr('مرتجع {0}', [name]),
                          onPressed: () => _returnSale(context, ref, s),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (onEdit != null && !s.isReturned && s.exchangeId == null)
                      Expanded(
                        child: PillButton(
                          label: tr('تعديل'),
                          kind: BtnKind.ghost,
                          small: true,
                          semanticsLabel: tr('تعديل {0}', [name]),
                          onPressed: onEdit,
                        ),
                      ),
                    if (onEdit != null && !s.isReturned && s.exchangeId == null && onDelete != null) const SizedBox(width: 8),
                    if (onDelete != null)
                      Expanded(
                        child: PillButton(
                          label: tr('حذف'),
                          kind: BtnKind.danger,
                          small: true,
                          semanticsLabel: tr('حذف {0}', [name]),
                          onPressed: onDelete,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
        ),
      ),
      ),
      ),
    );
  }
}

/// مرتجع: back to stock, kept in history, out of totals.
Future<void> _returnSale(BuildContext context, WidgetRef ref, Sale sale) async {
  final name = sale.note.isEmpty ? tr('قطعة') : sale.note;
  final ok = await askConfirm(
    context,
    title: tr('مرتجع'),
    message: tx('إرجاع «$name» (${fw(sale.weight)} غ عيار ${sale.karat}) إلى المخزون؟\nتبقى العملية في السجل بعلامة «مرتجع» ولا تُحتسب في المجاميع والتقارير.', tr('هل تريد إرجاع «{0}» ({1} جم عيار {2}) إلى المخزون؟\nتبقى العملية في السجل بعلامة «مرتجع» ولا تُحتسب في المجاميع والتقارير.', [name, fw(sale.weight), sale.karat])),
    okText: tr('تأكيد المرتجع'),
  );
  if (!ok) return;
  try {
    await ref.read(salesRepoProvider).update(sale.copyWith(returnedAt: () => ref.read(clockProvider).now()));
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(tx('رجعت القطعة للمخزون ✓', 'تمت إعادة القطعة إلى المخزون ✓'))));
  } on DataException catch (e) {
    if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.messageAr)));
  }
}

/// «الزبون: أم سامر  [باقي 100.00 $]».
class _CustomerLine extends ConsumerWidget {
  const _CustomerLine({required this.sale});
  final Sale sale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final id = sale.customerId!;
    final cust = ref.watch(customersProvider.select((v) => v.value?.where((x) => x.id == id).firstOrNull));
    if (cust == null) return const SizedBox.shrink();
    final debt = sale.debtUsd > 0
        ? ref.watch(customerDebtsProvider(id).select((v) => v.value?.where((d) => d.saleId == sale.id).firstOrNull))
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          Text.rich(
            TextSpan(
              text: tx('الزبون: ', 'العميل: '),
              children: [TextSpan(text: cust.name, style: const TextStyle(fontWeight: FontWeight.w700))],
            ),
            style: TextStyle(fontSize: 13, color: c.label),
          ),
          if (debt != null)
            debt.isPaid
                ? Badge2(tr('تم السداد'), bg: const Color(0xFFE5EAD9), fg: c.ok)
                : Badge2(tx('باقي ${DispCur.money(debt.remainingUsd)}', tr('المتبقي {0}', [DispCur.money(debt.remainingUsd)])), bg: const Color(0xFFF3E3D6), fg: const Color(0xFF6B2E1F)),
        ],
      ),
    );
  }
}

/// `.dayrow` of the month view.
class DayRow extends StatelessWidget {
  const DayRow({super.key, required this.date, required this.t, required this.onTap});
  final String date;
  final SaleTotals t;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: c.line, width: .5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          label: tx('${dayNameAr(date)} $date · ${fCount(t.count)} عملية · الصافي ${f4(t.net)} غ', tr('{0} {1} · {2} عملية · الصافي {3} جم', [dayNameAr(date), date, fCount(t.count), f4(t.net)])),
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            highlightColor: c.soft,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text('${dayNameAr(date)} ', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                      Text(date, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                      const Spacer(),
                      Text(tr('{0} عملية', [fCount(t.count)]), style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                    ],
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: tr('الوزن ')),
                        _ltr(fw(t.weight)),
                        TextSpan(text: tx(' غ · الصافي ', ' جم · الصافي ')),
                        _ltr(f4(t.net)),
                        TextSpan(text: tx(' غ', ' جم')),
                      ],
                    ),
                    style: TextStyle(fontSize: 13, color: c.label),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Number inside Arabic text, isolated left-to-right.
InlineSpan _ltr(String t) => TextSpan(text: '\u2066$t\u2069');

InlineSpan ltrSpan(String t) => _ltr(t);
