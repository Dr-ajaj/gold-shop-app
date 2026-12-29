/// Streams of the «الورشة» tab: workshops, their moves, custom orders and
/// repairs. Owners / managers only (the repositories return empty otherwise).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';

final workshopsProvider = StreamProvider<List<Workshop>>((ref) => ref.watch(workshopRepoProvider).watchWorkshops());

/// Every move of every workshop, newest first.
final workshopMovesProvider = StreamProvider<List<WorkshopMove>>((ref) => ref.watch(workshopRepoProvider).watchMoves());

final shopOrdersProvider = StreamProvider.family<List<ShopOrder>, OrderKind>(
  (ref, kind) => ref.watch(ordersRepoProvider).watchOrders(kind),
);

/// The Saudi base: workshop and repair grams of each karat for the branch on
/// screen (the whole shop with one branch). Gold handed to a workshop leaves
/// the stock, finished work comes back in, shop gold put into a repair leaves
/// it. Dar Dahab: always zero (its stock never counts the workshop).
final toolGramsProvider = Provider<ToolGrams Function(int karat)>((ref) {
  if (!HomeShop.saudi) return (_) => noToolGrams;
  ref.watch(branchTickProvider);
  final store = ref.watch(branchStoreProvider);
  // A real Saudi shop always has the store (its offline cache): it reads every
  // record, whoever is looking.
  if (store != null) {
    final view = store.view;
    return (k) => store.tools(k, view);
  }
  final moves = ref.watch(workshopMovesProvider).value ?? const <WorkshopMove>[];
  final orders = ref.watch(shopOrdersProvider(OrderKind.repair)).value ?? const <ShopOrder>[];
  return (k) => toolGramsOf(k, moves: moves, orders: orders);
});

/// Balance of each workshop (id → balance) from [workshopMovesProvider].
Map<String, WorkshopBalance> balancesOf(List<WorkshopMove> moves) {
  final by = <String, List<WorkshopMove>>{};
  for (final m in moves) {
    (by[m.workshopId] ??= []).add(m);
  }
  return {for (final e in by.entries) e.key: WorkshopBalance.of(e.value)};
}

/// «بحث» of the «الورشة» tab (the Saudi base): lower-cased, trimmed text.
String workshopQuery(String q) => q.trim().toLowerCase();

bool _has(String? s, String q) => s != null && s.toLowerCase().contains(q);

/// A workshop matches by its name, number, phone or note, or by the note of
/// any of its moves. Empty [q] = everything.
bool workshopMatches(Workshop w, List<WorkshopMove> moves, String q) =>
    q.isEmpty || _has(w.name, q) || _has(w.number, q) || _has(w.phone, q) || _has(w.note, q) || moves.any((m) => m.workshopId == w.id && _has(m.note, q));

/// An order / repair matches by its title, problem, note, customer or workshop.
bool orderMatches(ShopOrder o, String q, {String? customer, String? workshop}) =>
    q.isEmpty || _has(o.title, q) || _has(o.problem, q) || _has(o.note, q) || _has(customer, q) || _has(workshop, q);
