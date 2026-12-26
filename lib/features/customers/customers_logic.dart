import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';

/// Search by name or by phone digits (Arabic digits accepted).
List<CustomerBalance> filterCustomers(List<CustomerBalance> all, String query) {
  final q = query.trim();
  if (q.isEmpty) return all;
  final digits = normDigits(q).replaceAll(RegExp(r'\D'), '');
  return [
    for (final b in all)
      if (b.customer.name.contains(q) ||
          (digits.isNotEmpty && normDigits(b.customer.phone).replaceAll(RegExp(r'\D'), '').contains(digits)))
        b,
  ];
}

/// Total still owed by everybody.
double totalOwed(Iterable<CustomerBalance> all) =>
    all.fold(0.0, (a, b) => a + (b.balanceUsd > 0 ? b.balanceUsd : 0));

/// `null` when fine, else the Arabic error (name required, phone ≥ 9 digits when given).
String? validateCustomer(String name, String phone) {
  if (name.trim().isEmpty) return tx('اكتب اسم الزبون', 'اكتب اسم العميل');
  final d = normDigits(phone).replaceAll(RegExp(r'\D'), '');
  if (phone.trim().isNotEmpty && d.length < 9) return tx('رقم الموبايل غير صحيح', 'رقم الجوال غير صحيح');
  return null;
}

/// International digits for wa.me (`09xx…` → `963 9xx…`, `05xx…` → `966 5xx…`
/// in a Saudi shop).
String waPhone(String phone) {
  var d = normDigits(phone).replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('0')) d = '${Terms.saudi ? '966' : '963'}${d.substring(1)}';
  return d;
}

/// Plain-text statement (WhatsApp text).
String statementText({
  required String shopName,
  required Customer customer,
  required List<Sale> sales,
  required List<Debt> debts,
}) {
  final open = debts.where((d) => !d.isPaid).toList();
  final owed = open.fold(0.0, (a, d) => a + d.remainingUsd);
  return [
    '*$shopName*',
    'كشف حساب: ${customer.name}',
    '—————————',
    ...sales.map((s) => tx('${s.date} · ${s.note.isEmpty ? 'قطعة' : s.note} · ${fw(s.weight)} غ · ${DispCur.money(s.receivedUsd)}', '${s.date} · ${s.note.isEmpty ? 'قطعة' : s.note} · ${fw(s.weight)} جم · ${DispCur.money(s.receivedUsd)}')),
    '—————————',
    open.isNotEmpty ? tx('إجمالي الباقي عليك: ${DispCur.money(owed)}', 'إجمالي المتبقي عليك: ${DispCur.money(owed)}') : tx('لا توجد عليك مستحقات، شكراً ✦', 'لا توجد عليك مستحقات، شكراً ✦'),
    shopName,
  ].join('\n');
}

/// Plain-text invoice of one sale.
String invoiceText({required String shopName, Customer? customer, required Sale sale, double owedUsd = 0}) {
  return [
    '*$shopName*',
    tx('فاتورة مبيع', 'فاتورة بيع'),
    '—————————',
    'التاريخ: ${sale.date} (${dayNameAr(sale.date)})',
    if (customer != null) tx('الزبون: ${customer.name}', 'العميل: ${customer.name}'),
    'القطعة: ${sale.note.isEmpty ? 'قطعة' : sale.note} · عيار ${sale.karat}',
    tx('الوزن: ${fw(sale.weight)} غ (${weightWords(sale.weight)})', 'الوزن: ${fw(sale.weight)} جم (${weightWords(sale.weight)})'),
    'المبلغ: ${DispCur.money(sale.receivedUsd + owedUsd)}',
    if (owedUsd > 0) 'المدفوع: ${DispCur.money(sale.receivedUsd)}',
    if (owedUsd > 0) tx('الباقي عليك: ${DispCur.money(owedUsd)}', 'المتبقي عليك: ${DispCur.money(owedUsd)}'),
    '—————————',
    'شكراً لزيارتكم ✦ $shopName',
  ].join('\n');
}
