/// Streams of the «الورشة» tab: workshops, their moves, custom orders and
/// repairs. Owners / managers only (the repositories return empty otherwise).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';

final workshopsProvider = StreamProvider<List<Workshop>>((ref) => ref.watch(workshopRepoProvider).watchWorkshops());

/// Every move of every workshop, newest first.
final workshopMovesProvider = StreamProvider<List<WorkshopMove>>((ref) => ref.watch(workshopRepoProvider).watchMoves());

final shopOrdersProvider = StreamProvider.family<List<ShopOrder>, OrderKind>(
  (ref, kind) => ref.watch(ordersRepoProvider).watchOrders(kind),
);

/// Balance of each workshop (id → balance) from [workshopMovesProvider].
Map<String, WorkshopBalance> balancesOf(List<WorkshopMove> moves) {
  final by = <String, List<WorkshopMove>>{};
  for (final m in moves) {
    (by[m.workshopId] ??= []).add(m);
  }
  return {for (final e in by.entries) e.key: WorkshopBalance.of(e.value)};
}
