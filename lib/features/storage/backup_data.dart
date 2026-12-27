/// Full backup of the shop before a cleanup / reset (REFERENCE §21): every
/// record as plain tables (Arabic headers), shared by the PDF, Excel and Word
/// writers so the three files always hold the same numbers.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/data.dart';

/// One table of the backup.
class BackupTable {
  const BackupTable(this.title, this.columns, this.rows);
  final String title;
  final List<String> columns;

  /// Cells as display text, same length as [columns].
  final List<List<String>> rows;
}

class BackupData {
  const BackupData({required this.shopName, required this.takenAt, required this.tables});
  final String shopName;
  final DateTime takenAt;
  final List<BackupTable> tables;

  int get rowCount => tables.fold(0, (a, t) => a + t.rows.length);
}

String _n(num? v) => v == null ? '' : f2(v.toDouble());
String _d(DateTime? t) {
  if (t == null) return '';
  final l = t.toLocal();
  String p(int x) => x.toString().padLeft(2, '0');
  return '${l.year}-${p(l.month)}-${p(l.day)} ${p(l.hour)}:${p(l.minute)}';
}

/// Reads every record through the repositories (what this device can see), of
/// every branch whichever one is on the screen.
Future<BackupData> collectBackup(WidgetRef ref, {required String shopName}) async {
  final branches = ref.read(branchesProvider), view = branches?.view;
  if (view == null) return _collect(ref, shopName);
  branches!.show(null);
  try {
    return await _collect(ref, shopName);
  } finally {
    branches.show(view);
  }
}

Future<BackupData> _collect(WidgetRef ref, String shopName) async {
  final sales = await ref.read(salesRepoProvider).watchSales().first;
  final purchases = await ref.read(purchasesRepoProvider).watchPurchases().first;
  final expenses = await ref.read(expensesRepoProvider).watchExpenses().first;
  final cust = ref.read(customersRepoProvider);
  final customers = await cust.watchCustomers().first;
  final balances = await cust.watchBalances().first;
  final payments = await cust.watchAllDebtPayments().first;
  final closes = await ref.read(cashClosesRepoProvider).watchCloses().first;
  final opening = await ref.read(stockRepoProvider).watchOpening().first;
  final standalone = <(Customer, Debt)>[];
  for (final c in customers) {
    for (final d in await cust.watchDebts(c.id).first) {
      if (d.isStandalone) standalone.add((c, d));
    }
  }
  final names = {for (final c in customers) c.id: c.name};
  String who(String? id) => id == null ? '' : (names[id] ?? '');
  int byDate(String a, String b) => a.compareTo(b);

  return BackupData(
    shopName: shopName,
    takenAt: DateTime.now(),
    tables: [
      BackupTable('المبيعات', ['التاريخ', 'العيار', tx('الوزن (غ)', 'الوزن (جم)'), 'السعر \$', 'المقبوض \$', tx('الدين \$', 'المستحق \$'), 'الأجور', tx('الزبون', 'العميل'), 'ملاحظة', 'الحالة'], [
        for (final s in sales.toList()..sort((a, b) => byDate(a.date, b.date)))
          [s.date, '${s.karat}', _n(s.weight), _n(s.price), _n(s.receivedUsd), _n(s.debtUsd), _n(s.fee), who(s.customerId), s.note,
           s.deletedAt != null ? 'محذوفة' : (s.returnedAt != null ? 'مرتجعة' : '')],
      ]),
      BackupTable('المشتريات', ['التاريخ', 'العيار', tx('الوزن (غ)', 'الوزن (جم)'), 'السعر \$', 'الإجمالي \$', tx('الزبون', 'العميل'), 'ملاحظة'], [
        for (final p in purchases.toList()..sort((a, b) => byDate(a.date, b.date)))
          [p.date, '${p.karat}', _n(p.weight), _n(p.price), _n(p.total), who(p.customerId), p.note],
      ]),
      BackupTable(tx('الزبائن', 'العملاء'), ['الاسم', 'الهاتف', 'ملاحظات', tx('الدين \$', 'المستحق \$'), 'المدفوع \$', 'الرصيد \$', 'عدد المبيعات'], [
        for (final b in balances)
          [b.customer.name, b.customer.phone, b.customer.notes, _n(b.debtUsd), _n(b.paidUsd), _n(b.balanceUsd), '${b.salesCount}'],
      ]),
      BackupTable(tx('ديون منفصلة', 'مستحقات منفصلة'), ['التاريخ', tx('الزبون', 'العميل'), 'المبلغ \$', 'المدفوع \$', 'الباقي \$', 'ملاحظة'], [
        for (final (c, d) in standalone..sort((a, b) => byDate(a.$2.date, b.$2.date)))
          [d.date, c.name, _n(d.amountUsd), _n(d.paidUsd), _n(d.remainingUsd), d.note],
      ]),
      BackupTable(tx('دفعات الديون', 'دفعات المستحقات'), ['الوقت', tx('الزبون', 'العميل'), 'المبلغ \$', 'العملة', 'المبلغ بالعملة', 'الطريقة', 'ملاحظة'], [
        for (final p in payments.toList()..sort((a, b) => a.paidAt.compareTo(b.paidAt)))
          [_d(p.paidAt), who(p.customerId), _n(p.amountUsd), p.currency.code, _n(p.amount), p.method.labelAr, p.note],
      ]),
      BackupTable(tx('المصاريف', 'المصروفات'), const ['التاريخ', 'البند', 'المبلغ \$', 'ملاحظة'], [
        for (final e in expenses.toList()..sort((a, b) => byDate(a.date, b.date))) [e.date, e.category, _n(e.amountUsd), e.note],
      ]),
      BackupTable('إغلاق الصندوق', const ['التاريخ', 'المتوقع', 'المعدود', 'ملاحظة'], [
        for (final c in closes.toList()..sort((a, b) => byDate(a.date, b.date)))
          [c.date, _kv(c.expected), _kv(c.counted), c.note],
      ]),
      BackupTable('المخزون الافتتاحي', ['العيار', tx('الغرامات', 'الجرامات')], [
        for (final e in opening.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) ['${e.key}', _n(e.value)],
      ]),
    ],
  );
}

String _kv(Map<String, double> m) => [for (final e in m.entries) '${e.key}: ${f2(e.value)}'].join(' · ');
