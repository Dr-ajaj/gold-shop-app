/// State of the main tab (الرئيسية): which segment, day/month mode, picked
/// date, picked karat, the open form — plus the data streams it shows.
library;

import 'package:gold_shop_app/features/sales/voice/voice_parse.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';

import 'sale_drafts.dart';

/// بيع / شراء segment.
enum MainSegment { sale, buy, exchange }

class MainSegmentNotifier extends Notifier<MainSegment> {
  @override
  MainSegment build() => MainSegment.sale;
  void set(MainSegment s) => state = s;
}

final mainSegmentProvider = NotifierProvider<MainSegmentNotifier, MainSegment>(MainSegmentNotifier.new);

/// يومي / شهري summary.
enum SaleMode { day, month }

class SaleModeNotifier extends Notifier<SaleMode> {
  @override
  SaleMode build() => SaleMode.day;
  void set(SaleMode m) => state = m;
}

final saleModeProvider = NotifierProvider<SaleModeNotifier, SaleMode>(SaleModeNotifier.new);

/// Selected day `yyyy-mm-dd` (month mode uses its month).
class SelDateNotifier extends Notifier<String> {
  @override
  String build() {
    // New day: follow it only if the user was still on the old today.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev != null && state == prev) state = next;
    });
    return ref.read(todayProvider);
  }

  void set(String d) => state = d;

  /// Prototype `shiftMonth`: current month → today, other months → the 1st.
  void shiftMonth(int d) {
    final p = state.substring(0, 7).split('-').map(int.parse).toList();
    final dt = DateTime(p[0], p[1] + d, 1);
    final ym = '${dt.year}-${dt.month.toString().padLeft(2, '0')}';
    final today = ref.read(todayProvider);
    state = ym == today.substring(0, 7) ? today : '$ym-01';
  }
}

final selDateProvider = NotifierProvider<SelDateNotifier, String>(SelDateNotifier.new);

/// Id of the one expanded sale card (null = all collapsed); accordion.
class OpenSaleCardNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Opens [id] (closing any other), or closes it if it is already open.
  void toggle(String id) => state = state == id ? null : id;
}

final openSaleCardProvider = NotifierProvider<OpenSaleCardNotifier, String?>(OpenSaleCardNotifier.new);

/// Karat shown in the prices card and pre-selected in new forms
/// (starts from the shop setting, then follows the picker on this device).
class SelKaratNotifier extends Notifier<int> {
  @override
  int build() => ref.watch(shopSettingsProvider.select((s) => s.value?.selKarat ?? 21));
  void set(int k) => state = k;
}

final selKaratProvider = NotifierProvider<SelKaratNotifier, int>(SelKaratNotifier.new);

/// Sales of a month `yyyy-mm` (newest first, as the repository returns them).
final monthSalesProvider = StreamProvider.family<List<Sale>, String>(
  (ref, ym) => ref.watch(salesRepoProvider).watchSales(range: DateRange.month(ym)),
);

/// Sales per day (`yyyy-mm-dd` → count) of [sales], counted ones only
/// (rings in the day picker).
Map<String, int> saleDayCounts(Iterable<Sale> sales) {
  final m = <String, int>{};
  for (final s in sales) {
    if (s.counts) m.update(s.date, (n) => n + 1, ifAbsent: () => 1);
  }
  return m;
}

/// Purchases of a month `yyyy-mm`.
final monthPurchasesProvider = StreamProvider.family<List<Purchase>, String>(
  (ref, ym) => ref.watch(purchasesRepoProvider).watchPurchases(range: DateRange.month(ym)),
);

/// Every sale (duplicate check, last fee).
final allSalesProvider = StreamProvider<List<Sale>>((ref) => ref.watch(salesRepoProvider).watchSales());

final customersProvider = StreamProvider<List<Customer>>((ref) => ref.watch(customersRepoProvider).watchCustomers());

/// Debts of one customer (for the debt badge on sale cards).
final customerDebtsProvider = StreamProvider.family<List<Debt>, String>(
  (ref, id) => ref.watch(customersRepoProvider).watchDebts(id),
);

/// Totals of the month bar (month of [selDateProvider]).
final monthNetProvider = Provider<SaleTotals>((ref) {
  final ym = ref.watch(selDateProvider.select((d) => d.substring(0, 7)));
  final list = ref.watch(monthSalesProvider(ym)).value ?? const <Sale>[];
  return totals(list.where((s) => s.counts).map((s) => s.input));
});

/// Sales in the current scope (the day, or the whole month), in createdAt order.
final scopeSalesProvider = Provider<List<Sale>>((ref) => ref.watch(modeSalesProvider(ref.watch(saleModeProvider))));

/// The same for «يومي» or «شهري», whichever is open.
final modeSalesProvider = Provider.family<List<Sale>, SaleMode>((ref, mode) {
  final d = ref.watch(selDateProvider);
  final list = ref.watch(monthSalesProvider(d.substring(0, 7))).value ?? const <Sale>[];
  final inScope = mode == SaleMode.day ? list.where((s) => s.date == d).toList() : list.toList();
  if (mode == SaleMode.day) {
    inScope.sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
  }
  return inScope;
});

final liraModeProvider = Provider<LiraMode>(
  (ref) => ref.watch(shopSettingsProvider.select((s) => s.value?.liraMode ?? LiraMode.newLira)),
);

/// Default rate of a day (prototype `defRate`): the rate stored with that
/// day's latest sale, else the current Telegram dollar rate (conv side).
double? defaultRateFor(String date, List<Sale> sameMonthSales, PricesState prices) {
  final withRate = sameMonthSales.where((s) => s.date == date && (s.rate ?? 0) > 0).toList()
    ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
  if (withRate.isNotEmpty) return withRate.first.rate;
  return prices.fx?.pick(prices.convSide);
}

/// What the sale form is doing: closed, new sale, or editing [editing].
class SaleFormRequest {
  const SaleFormRequest.create({this.customerId, this.voice}) : editing = null, draft = null, issue = false;
  const SaleFormRequest.edit(Sale this.editing) : customerId = null, draft = null, issue = false, voice = null;

  /// Reopens a saved draft: to change it, or ([issue]) to turn it into an invoice.
  const SaleFormRequest.draft(SaleDraft this.draft, {this.issue = false}) : editing = null, customerId = null, voice = null;

  /// What was said to the mic, to fill a new sale with.
  final VoiceSale? voice;
  final Sale? editing;

  /// Pre-selected customer for a new sale.
  final String? customerId;
  final SaleDraft? draft;
  final bool issue;
}

class SaleFormNotifier extends Notifier<SaleFormRequest?> {
  @override
  SaleFormRequest? build() => null;
  void open(SaleFormRequest r) => state = r;
  void close() => state = null;
}

final saleFormProvider = NotifierProvider<SaleFormNotifier, SaleFormRequest?>(SaleFormNotifier.new);

/// Sales of the basket saved last (several pieces, one customer), for the
/// «فاتورة وحدة للكل / فواتير منفصلة» choice; empty once handled.
class LastBasketNotifier extends Notifier<List<Sale>> {
  @override
  List<Sale> build() => const [];
  void set(List<Sale> s) => state = s;
  void clear() => state = const [];
}

final lastBasketProvider = NotifierProvider<LastBasketNotifier, List<Sale>>(LastBasketNotifier.new);
