import 'package:gold_shop_app/features/export/file_delivery.dart' show deliveryText;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:go_router/go_router.dart';
import 'package:gold_shop_app/app/routes.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart' show HiddenDataCard, maskDigits;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';

import '../sales/sales_providers.dart' show MainSegment, SaleFormRequest, mainSegmentProvider, saleFormProvider;
import '../settings/widgets/kit.dart';
import '../workshop/workshop_books.dart' show openOrdersOf;
import '../workshop/workshop_providers.dart' show shopOrdersProvider;
import 'customer_form.dart';
import 'customer_records.dart';
import 'debt_forms.dart';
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
        if (msg != null && msg.isNotEmpty) showToast(context, deliveryText(msg));
      }
    } on Object catch (e) {
      if (context.mounted) showToast(context, sendErrorText(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    // Hidden from the developer: no name, no statement, no history.
    if (ref.watch(numbersMaskedProvider)) return SubPage(title: tx('الزبون', 'العميل'), backLabel: tx('الزبائن', 'العملاء'), child: HiddenDataCard());
    final cust = ref.watch(customerProvider(customerId)).value;
    final sales = ref.watch(customerSalesProvider(customerId)).value ?? const <Sale>[];
    final debts = ref.watch(customerDebtsProvider(customerId)).value ?? const <Debt>[];
    final role = ref.watch(currentRoleProvider);
    final canPurch = role?.canManagePurchases ?? false;
    final purchases = canPurch ? ref.watch(customerPurchasesProvider(customerId)).value ?? const <Purchase>[] : const <Purchase>[];
    if (cust == null) return SubPage(title: '', backLabel: tx('الزبائن', 'العملاء'), child: SizedBox());
    final owed = debts.fold<double>(0, (a, d) => a + d.remainingUsd);
    final totalRecv = sales.where((s) => s.counts).fold<double>(0, (a, s) => a + s.receivedUsd);
    final sortedDebts = [...debts]..sort((a, b) => (a.isPaid ? 1 : 0) - (b.isPaid ? 1 : 0));
    // The Saudi base: what this customer paid upfront on orders not delivered
    // yet, and what is left on them.
    final open = HomeShop.saudi
        ? openOrdersOf(customerId, [...?ref.watch(shopOrdersProvider(OrderKind.custom)).value, ...?ref.watch(shopOrdersProvider(OrderKind.repair)).value])
        : const <ShopOrder>[];
    return SubPage(
      title: cust.name,
      backLabel: tx('الزبائن', 'العملاء'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: Row(
              children: [
                IconBox(null, soft: true, text: cust.name.isEmpty ? tr('؟') : String.fromCharCode(cust.name.runes.first)),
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
                if (role?.canEditCustomers ?? false) PillButton(tr('تعديل'), key: const ValueKey('cuEdit'), kind: BtnKind.ghost, size: BtnSize.xs, onPressed: () => showCustomerForm(context, ref, customer: cust)),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(child: StatTile(label: tr('المشتريات'), value: '${fCount(sales.length)} · ${DispCur.money(totalRecv)}')),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: tx('الباقي عليه ${DispCur.sym}', tr('المتبقي عليه {0}', [DispCur.sym])), value: DispCur.amt(owed), negative: owed > 0.005)),
            ],
          ),
          if (open.isNotEmpty) ...[
            const SizedBox(height: 12),
            ShopCard(
              key: const ValueKey('cuOrders'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('طلبات الورشة المفتوحة')),
                  KvRow(tr('المدفوع مقدماً {0}', [DispCur.sym]), DispCur.amt(open.fold<double>(0, (a, o) => a + o.deposit)), bold: true),
                  for (final o in open)
                    KvRow(
                      '${o.kind == OrderKind.repair ? tx('تصليح', 'إصلاح') : tr('تفصيل')}: ${o.title}',
                      o.paidInFull
                          ? tr('مدفوع بالكامل')
                          : [tr('مقدماً {0}', [DispCur.amt(o.deposit)]), if (o.total > 0) tr('المتبقي {0}', [DispCur.amt(o.remaining)])].join(' · '),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: SendLock(child: PillButton(tr('كشف حساب'), key: const ValueKey('cuState'), kind: BtnKind.wa, onPressed: NumMask.on ? null : () => _share(context, () => shareCustomerStatement(ref, cust))))),
              const SizedBox(width: 10),
              if (role?.canAddSales ?? false)
                Expanded(child: PillButton(tx('+ بيع لهذا الزبون', '+ بيع جديد'), key: const ValueKey('cuSale'), onPressed: () {
                  ref.read(mainSegmentProvider.notifier).set(MainSegment.sale);
                  ref.read(saleFormProvider.notifier).open(SaleFormRequest.create(customerId: cust.id));
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  context.go(Routes.main);
                })),
            ],
          ),
          if (role?.canRecordDebtPayments ?? false) ...[
            const SizedBox(height: 10),
            PillButton(tr('+ تسجيل دفعة'), key: const ValueKey('cuDebt'), kind: BtnKind.ghost, block: true, onPressed: () => showDebtForm(context, cust)),
          ],
          const SizedBox(height: 16),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('المستحقات')),
                if (sortedDebts.isEmpty)
                  Padding(padding: const EdgeInsets.all(10), child: Center(child: Text(tr('لا توجد مستحقات'), style: TextStyle(color: c.label))))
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
                                Text(d.note.isEmpty ? (d.isStandalone ? tr('دفعة مؤجلة') : tx('باقي ثمن قطعة', 'المتبقي من ثمن قطعة')) : d.note),
                                Text(d.date, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: c.label)),
                              ],
                            ),
                          ),
                          if (d.isPaid)
                            TagPill(tr('مدفوع'), kind: TagKind.paid)
                          else ...[
                            LiraText(DispCur.money(d.remainingUsd), style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (role?.canRecordDebtPayments ?? false) ...[
                              const SizedBox(width: 8),
                              PillButton(tr('تم الدفع'), key: ValueKey('pay_${d.key}'), size: BtnSize.xs, onPressed: () => showDebtPaymentSheet(context, cust, d)),
                            ],
                          ],
                        ],
                      ),
                    ),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 8), child: Text(tr('سجل المشتريات'), style: TextStyle(fontWeight: FontWeight.w700, color: c.label))),
          if (sales.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Center(child: Text(tx('لا توجد عمليات لهذا الزبون', 'لا توجد عمليات لهذا العميل'), style: TextStyle(color: c.label))))
          else
            for (final s in sales)
              _SaleTile(
                sale: s,
                debt: debts.where((d) => d.saleId == s.id).firstOrNull,
                onInvoice: () => _share(context, () => shareSaleInvoice(ref, s)),
                onEdit: (role?.canEditSales ?? false) ? () => showEditSaleRecord(context, s) : null,
              ),
          if (purchases.isNotEmpty) ...[
            Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 8), child: Text(tx('ذهب اشتريناه منه', 'مشتريات من العميل'), style: TextStyle(fontWeight: FontWeight.w700, color: c.label))),
            ListCard(
              children: [
                for (final p in purchases)
                  ListRow(
                    key: ValueKey('cp_${p.id}'),
                    title: tx('${fw(p.weight)} غ عيار ${p.karat} · ${DispCur.money(p.total)}', tr('{0} جم عيار {1} · {2}', [fw(p.weight), p.karat, DispCur.money(p.total)])),
                    subtitle: [p.date, if (p.note.isNotEmpty) maskDigits(p.note)].join(' · '),
                    onTap: () => showEditPurchaseRecord(context, p),
                  ),
              ],
            ),
          ],
          if (role?.canEditCustomers ?? false) ...[
            const SizedBox(height: 8),
            PillButton(
              tx('حذف الزبون نهائياً', 'حذف العميل نهائياً'),
              key: const ValueKey('cuDelete'),
              kind: BtnKind.danger,
              block: true,
              onPressed: () async {
                final allPurch = ref.read(customerPurchasesProvider(customerId)).value?.length ?? purchases.length;
                if (await confirmDeleteCustomer(context, ref, cust, sales: sales.length, purchases: allPurch) && context.mounted) {
                  showToast(context, tx('حُذف الزبون مع جميع سجلاته', 'تم حذف العميل وجميع سجلاته'));
                  Navigator.of(context).maybePop();
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({required this.sale, required this.debt, required this.onInvoice, this.onEdit});
  final Sale sale;
  final Debt? debt;
  final VoidCallback onInvoice;
  final VoidCallback? onEdit;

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
              Expanded(child: Text(sale.note.isEmpty ? tr('قطعة') : sale.note, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: c.value))),
              if (sale.isReturned) ...[TagPill(tr('مرتجع'), kind: TagKind.debt), const SizedBox(width: 6)],
              TagPill(tr('عيار {0}', [sale.karat])),
            ],
          ),
          if (debt != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Align(alignment: AlignmentDirectional.centerStart, child: debt!.isPaid ? TagPill(tr('تم السداد'), kind: TagKind.paid) : TagPill(tx('باقي ${ltr(LocalCur.n2(debt!.remainingUsd))} ${LocalCur.sym}', tr('المتبقي {0} {1}', [ltr(LocalCur.n2(debt!.remainingUsd)), LocalCur.sym])), kind: TagKind.debt)),
            ),
          KvRow(tr('التاريخ'), sale.date),
          KvRow(tr('الوزن'), tx('${fw(sale.weight)} غ', tr('{0} جم', [fw(sale.weight)]))),
          Text(weightWords(sale.weight), style: TextStyle(fontSize: 12, color: c.label)),
          KvRow(tr('المستلم'), DispCur.money(sale.receivedUsd)),
          KvRow(tr('الربح الإجمالي {0}', [DispCur.sym]), DispCur.amt(e.grossUSD)),
          KvRow(tx('الربح الإجمالي (غ)', 'الربح الإجمالي (جم)'), f4(e.grossGrams)),
          const SizedBox(height: 6),
          HeroValue(label: tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), value: tx('${f4(e.net)} غ', tr('{0} جم', [f4(e.net)])), negative: e.net < 0, size: 22),
          const SizedBox(height: 10),
          // A row while it fits; on a narrow card the second button goes under.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SendLock(child: PillButton(tr('إرسال الفاتورة'), key: ValueKey('inv_${sale.id}'), kind: BtnKind.wa, size: BtnSize.sm, onPressed: NumMask.on ? null : onInvoice)),
              if (onEdit != null) PillButton(tr('تعديل'), key: ValueKey('recEdit_${sale.id}'), kind: BtnKind.ghost, size: BtnSize.sm, onPressed: onEdit),
            ],
          ),
        ],
      ),
    );
  }
}
