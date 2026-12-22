/// Inputs of the reports / export / invoice features, built from the data
/// layer's [Sale] / [Purchase] / [Expense] contracts.
library;

import 'package:flutter/foundation.dart';

import '../../data/data.dart';

/// Everything the reports and the exports read (all non-deleted records).
@immutable
class ExportData {
  const ExportData({
    this.sales = const [],
    this.purchases = const [],
    this.expenses = const [],
    this.customerNames = const {},
  });
  const ExportData.empty() : this();

  final List<Sale> sales;
  final List<Purchase> purchases;
  final List<Expense> expenses;

  /// customer id → name.
  final Map<String, String> customerNames;

  String? customerNameOf(Sale s) => s.customerId == null ? null : customerNames[s.customerId];

  /// Sales of `from..to` (ISO dates, inclusive), oldest first.
  List<Sale> salesIn(String from, String to) =>
      sales.where((s) => s.date.compareTo(from) >= 0 && s.date.compareTo(to) <= 0).toList()..sort(compareSales);

  List<Purchase> purchasesIn(String from, String to) =>
      purchases.where((p) => p.date.compareTo(from) >= 0 && p.date.compareTo(to) <= 0).toList()
        ..sort((a, b) {
          final c = a.date.compareTo(b.date);
          return c != 0 ? c : _ms(a.createdAt).compareTo(_ms(b.createdAt));
        });
}

int _ms(DateTime? d) => d?.millisecondsSinceEpoch ?? 0;

/// Date, then creation time (the owner's order).
int compareSales(Sale a, Sale b) {
  final c = a.date.compareTo(b.date);
  return c != 0 ? c : _ms(a.createdAt).compareTo(_ms(b.createdAt));
}

/// Options shared by the exports and the invoice images.
@immutable
class ExportOptions {
  const ExportOptions({this.liraMode = LiraMode.newLira, this.defaultRate = 0});

  /// How SYP amounts are written.
  final LiraMode liraMode;

  /// Dollar rate (new SYP per USD) for sales that did not store their own.
  final double defaultRate;

  double rateOf(Sale s) => (s.rate != null && s.rate! > 0) ? s.rate! : defaultRate;
}

extension SaleExportX on Sale {
  /// Item label used in rankings and invoices.
  String get itemLabel => note.trim().isEmpty ? 'قطعة' : note.trim();

  /// `yyyy-mm`.
  String get ym => date.substring(0, 7);
}
