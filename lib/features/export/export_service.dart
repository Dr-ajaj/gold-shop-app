/// Glue between the data layer and the PDF / Excel exporters.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/data.dart';
import '../../core/widgets/number_mask.dart' show maskedExportNote;
import 'export_assets.dart';
import 'export_models.dart';
import 'file_delivery.dart';
import 'invoice_image.dart' show exportOptionsOf;
import 'pdf_report.dart';
import 'stock_period.dart';
import 'xlsx_report.dart';

/// All records the reports/exports read, live (sales, purchases, expenses,
/// customer names).
final exportDataProvider = StreamProvider<ExportData>((ref) {
  final sales = ref.watch(salesRepoProvider).watchSales();
  final purchases = ref.watch(purchasesRepoProvider).watchPurchases();
  final expenses = ref.watch(expensesRepoProvider).watchExpenses();
  final customers = ref.watch(customersRepoProvider).watchCustomers();
  final c = StreamController<ExportData>();
  List<Sale>? s;
  List<Purchase>? p;
  List<Expense>? e;
  List<Customer>? cu;
  void emit() {
    if (s == null || p == null || e == null || cu == null || c.isClosed) return;
    c.add(ExportData(sales: s!.where((x) => x.counts).toList(), purchases: p!, expenses: e!, customerNames: {for (final x in cu!) x.id: x.name}));
  }

  final subs = [
    sales.listen((v) { s = v; emit(); }, onError: c.addError),
    purchases.listen((v) { p = v; emit(); }, onError: c.addError),
    expenses.listen((v) { e = v; emit(); }, onError: c.addError),
    customers.listen((v) { cu = v; emit(); }, onError: c.addError),
  ];
  ref.onDispose(() {
    for (final x in subs) {
      x.cancel();
    }
    c.close();
  });
  return c.stream;
});

enum ExportKind { pdf, xlsx }

class ExportOutcome {
  const ExportOutcome(this.message, {this.ok = false});
  final String message;
  final bool ok;
}

/// Validates the range, builds the file and delivers it. Never throws.
Future<ExportOutcome> runExport(WidgetRef ref, ExportKind kind, String? from, String? to) => Terms.inArabic(() async {
  // «وضع الخصوصية»: nothing leaves the app while the numbers are hidden.
  if (NumMask.on) return ExportOutcome(maskedExportNote);
  if (from == null || to == null || from.isEmpty || to.isEmpty) {
    return const ExportOutcome('اختر تاريخ البداية والنهاية');
  }
  if (from.compareTo(to) > 0) return const ExportOutcome('تاريخ البداية بعد تاريخ النهاية');
  try {
    // Kept listened while it loads: a bare read of a stream nobody watches
    // (the home export card) is disposed before its first value and threw
    // ProviderDisposedException → «حدث خطأ أثناء إنشاء ملف PDF».
    final keep = ref.listenManual(exportDataProvider, (_, _) {});
    final ExportData data;
    try {
      data = await ref.read(exportDataProvider.future);
    } finally {
      keep.close();
    }
    final hasSales = data.salesIn(from, to).isNotEmpty;
    // The sample shop also exports the stock of the period (الجرد) and clients.
    final store = ref.read(branchesProvider);
    StockPeriod? stock;
    if (store != null) {
      final customers = await ref.read(customersRepoProvider).watchCustomers().first;
      final sales = data.salesIn(from, to);
      stock = stockPeriod(store, from, to, [
        for (final c in customers)
          if (sales.any((s) => s.customerId == c.id)) StockClient(c.name, c.phone, [for (final s in sales) if (s.customerId == c.id) s]),
      ]);
    }
    final hasAny = hasSales || data.purchasesIn(from, to).isNotEmpty;
    final hasStock = stock != null && stock.rows.isNotEmpty;
    if (!hasStock && (kind == ExportKind.pdf ? !hasSales : !hasAny)) {
      return const ExportOutcome('لا توجد عمليات بيع في هذه الفترة');
    }
    final shop = ref.read(shopConfigProvider);
    final options = exportOptionsOf(ref);
    final stem = shop.shopId.replaceAll('_', '');
    final delivery = ref.read(fileDeliveryProvider);
    if (kind == ExportKind.pdf) {
      final assets = await ExportAssets.load(shop);
      final pdf = await buildSalesPdf(data: data, from: from, to: to, shop: shop, assets: assets, options: options, stock: stock);
      final r = await delivery.deliver(bytes: pdf.bytes, filename: '${stem}_${from}_$to.pdf', mime: 'application/pdf');
      return ExportOutcome(r.message, ok: !r.cancelled);
    }
    final bytes = buildLedgerXlsx(data: data, from: from, to: to, shopName: shop.nameAr, options: options, stock: stock);
    final r = await delivery.deliver(
      bytes: bytes,
      filename: '${stem}_${from}_$to.xlsx',
      mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
    return ExportOutcome(r.message, ok: !r.cancelled);
  } catch (e, st) {
    debugPrint('export failed: $e\n$st');
    final base = kind == ExportKind.pdf ? 'حدث خطأ أثناء إنشاء ملف PDF' : 'حدث خطأ أثناء إنشاء الملف';
    return ExportOutcome('$base ($e)');
  }
});

