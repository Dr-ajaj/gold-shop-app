import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';

final customerBalancesProvider = StreamProvider<List<CustomerBalance>>((ref) => ref.watch(customersRepoProvider).watchBalances());
final customerProvider = StreamProvider.family<Customer?, String>((ref, id) => ref.watch(customersRepoProvider).watchCustomer(id));
final customerDebtsProvider = StreamProvider.family<List<Debt>, String>((ref, id) => ref.watch(customersRepoProvider).watchDebts(id));
/// Purchases (old gold taken in) of one customer, newest first.
final customerPurchasesProvider = StreamProvider.family<List<Purchase>, String>(
  (ref, id) => ref.watch(purchasesRepoProvider).watchPurchases().map((l) => l.where((p) => p.customerId == id).toList()),
);
final customerSalesProvider = StreamProvider.family<List<Sale>, String>((ref, id) => ref.watch(salesRepoProvider).watchSales(customerId: id));
