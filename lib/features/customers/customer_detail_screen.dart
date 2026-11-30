import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:gold_shop_app/app/routes.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'package:material_ui/material_ui.dart';

import '../sales/sales_providers.dart' show MainSegment, SaleFormRequest, mainSegmentProvider, saleFormProvider;
import '../settings/widgets/kit.dart';
import 'customer_form.dart';
import 'customers_providers.dart';

/// One customer: totals, debts with «تم الدفع», history, invoice/statement images.
class CustomerDetailScreen extends ConsumerWidget {
  const CustomerDetailScreen({super.key, required this.customerId});
  final String customerId;

  Future<void> _share(BuildContext context, Future<Object?> Function() job) async {
    try {
      final r = await job();
      if (r is Object && context.mounted) {
        final msg = (r as dynamic).message as String?;
        if (msg != null && msg.isNotEmpty) showToast(context, msg);
      }
    } on Object {
      if (context.mounted) showToast(context, 'تعذّر التصدير');
    }
  }

  Future<void> _pay(BuildContext context, WidgetRef ref, Customer c, Debt d) async {
    final ok = await confirmDialog(context, title: 'تسجيل دفع', message: 'تأكيد إنو ${c.name} دفع ${f2(d.remainingUsd)} \$؟', confirmLabel: 'تم الدفع');
    if (!ok) return;
    try {
      await ref.read(customersRepoProvider).addDebtPayment(DebtPayment.create(customerId: c.id, amountUsd: d.remainingUsd, saleId: d.saleId));
      if (context.mounted) showToast(context, 'تم ✓');
    } on DataException catch (e) {
      if (context.mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final cust = ref.watch(customerProvider(customerId)).value;
    final sales = ref.watch(customerSalesProvider(customerId)).value ?? const <Sale>[];
    final debts = ref.watch(customerDebtsProvider(customerId)).value ?? const <Debt>[];
    final role = ref.watch(currentRoleProvider);
    if (cust == null) return const SubPage(title: '', backLabel: 'الزبائن', child: SizedBox());
    final owed = debts.fold<double>(0, (a, d) => a + d.remainingUsd);
    final totalRecv = sales.fold<double>(0, (a, s) => a + s.receivedUsd);
    final sortedDebts = [...debts]..sort((a, b) => (a.isPaid ? 1 : 0) - (b.isPaid ? 1 : 0));
    return SubPage(
      title: cust.name,
      backLabel: 'الزبائن',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: Row(
              children: [
                IconBox(null, soft: true, text: cust.name.isEmpty ? '؟' : String.fromCharCode(cust.name.runes.first)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cust.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: c.value)),
                      Text(cust.phone.isEmpty ? '—' : cust.phone, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: c.label)),
                    ],
                  ),
                ),
                if (role?.canEditCustomers ?? false) PillButton('تعديل', key: const ValueKey('cuEdit'), kind: BtnKind.ghost, size: BtnSize.xs, onPressed: () => showCustomerForm(context, ref, customer: cust)),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(child: StatTile(label: 'المشتريات', value: '${sales.length} · ${f2(totalRecv)} \$')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: r'الباقي عليه $', value: f2(owed), negative: owed > 0.005)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: PillButton('كشف حساب', key: const ValueKey('cuState'), kind: BtnKind.wa, onPressed: () => _share(context, () => shareCustomerStatement(ref, cust)))),
              const SizedBox(width: 10),
              if (role?.canAddSales ?? false)
                Expanded(child: PillButton('+ بيع لهالزبون', key: const ValueKey('cuSale'), onPressed: () {
                  ref.read(mainSegmentProvider.notifier).set(MainSegment.sale);
                  ref.read(saleFormProvider.notifier).open(SaleFormRequest.create(customerId: cust.id));
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  context.go(Routes.main);
                })),
            ],
          ),
          const SizedBox(height: 16),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardTitle('الديون'),
                if (sortedDebts.isEmpty)
                  Padding(padding: const EdgeInsets.all(10), child: Center(child: Text('ما عليه ديون', style: TextStyle(color: c.label))))
                else
                  for (final d in sortedDebts)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.line, width: .5))),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(d.note.isEmpty ? 'باقي ثمن قطعة' : d.note),
                                Text(d.date, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: c.label)),
                              ],
                            ),
                          ),
                          if (d.isPaid)
                            const TagPill('مدفوع', kind: TagKind.paid)
                          else ...[
                            Text('${f2(d.remainingUsd)} \$', style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (role?.canRecordDebtPayments ?? false) ...[
                              const SizedBox(width: 8),
                              PillButton('تم الدفع', key: ValueKey('pay_${d.saleId}'), size: BtnSize.xs, onPressed: () => _pay(context, ref, cust, d)),
                            ],
                          ],
                        ],
                      ),
                    ),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 8), child: Text('سجل المشتريات', style: TextStyle(fontWeight: FontWeight.w700, color: c.label))),
          if (sales.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Center(child: Text('ما في عمليات لهالزبون', style: TextStyle(color: c.label))))
          else
            for (final s in sales) _SaleTile(sale: s, debt: debts.where((d) => d.saleId == s.id).firstOrNull, onInvoice: () => _share(context, () => shareSaleInvoice(ref, s))),
        ],
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({required this.sale, required this.debt, required this.onInvoice});
  final Sale sale;
  final Debt? debt;
  final VoidCallback onInvoice;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final e = sale.calc_;
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(sale.note.isEmpty ? 'قطعة' : sale.note, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.value))),
              TagPill('عيار ${sale.karat}'),
            ],
          ),
          if (debt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(alignment: AlignmentDirectional.centerStart, child: debt!.isPaid ? const TagPill('الدين مدفوع', kind: TagKind.paid) : TagPill('باقي ${ltr(f2(debt!.remainingUsd))} \$', kind: TagKind.debt)),
            ),
          KvRow('التاريخ', sale.date),
          KvRow('الوزن', '${fw(sale.weight)} غ'),
          Text(weightWords(sale.weight), style: TextStyle(fontSize: 12, color: c.label)),
          KvRow('المستلم', '${f2(sale.receivedUsd)} \$'),
          KvRow(r'الربح الإجمالي $', f2(e.grossUSD)),
          KvRow('الربح الإجمالي (غ)', f4(e.grossGrams)),
          const SizedBox(height: 6),
          HeroValue(label: 'صافي الربح (غرام)', value: '${f4(e.net)} غ', negative: e.net < 0, size: 22),
          const SizedBox(height: 10),
          Align(alignment: AlignmentDirectional.centerStart, child: PillButton('إرسال الفاتورة', key: ValueKey('inv_${sale.id}'), kind: BtnKind.wa, size: BtnSize.sm, onPressed: onInvoice)),
        ],
      ),
    );
  }
}
