/// State of the شراء segment: the selected month and the open form.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';

/// Selected month `yyyy-mm` (starts at the current month).
class BuyMonthNotifier extends Notifier<String> {
  @override
  String build() {
    // New month: follow it only if the user was still on the old current month.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev != null && state == prev.substring(0, 7)) state = next.substring(0, 7);
    });
    return ref.read(todayProvider).substring(0, 7);
  }
  void set(String ym) => state = ym;
}

final buyMonthProvider = NotifierProvider<BuyMonthNotifier, String>(BuyMonthNotifier.new);

/// Null = closed; [PurchaseFormRequest.editing] null = new purchase.
class PurchaseFormRequest {
  const PurchaseFormRequest([this.editing]);
  final Purchase? editing;
}

class PurchaseFormNotifier extends Notifier<PurchaseFormRequest?> {
  @override
  PurchaseFormRequest? build() => null;
  void open(PurchaseFormRequest r) => state = r;
  void close() => state = null;
}

final purchaseFormProvider = NotifierProvider<PurchaseFormNotifier, PurchaseFormRequest?>(PurchaseFormNotifier.new);

/// Every purchase (last-price fallback of the form).
final allPurchasesProvider = StreamProvider<List<Purchase>>(
  (ref) => ref.watch(purchasesRepoProvider).watchPurchases(),
);
