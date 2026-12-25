import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';

import 'data/app_lock.dart';
import 'data/lock_store.dart';
import 'data/web_lock.dart';
import 'data/update_service.dart';
import 'updater_providers.dart';

// ---- app lock (device-local, not part of the data contracts) ----

final lockStoreProvider = Provider<LockStore>((ref) => kIsWeb ? WebLockStore() : FileLockStore());
final biometricProvider = Provider<BiometricAuth>((ref) => kIsWeb ? WebPasskeyBiometric() : LocalAuthBiometric());

/// App lock controller; the lock gate calls `init()` once at startup.
final appLockProvider = Provider<AppLockController>((ref) {
  final c = AppLockController(store: ref.watch(lockStoreProvider), biometric: ref.watch(biometricProvider));
  ref.onDispose(c.dispose);
  return c;
});

// ---- updates ----

final updateCheckerProvider = Provider<UpdateChecker>((ref) => UpdateChecker());

/// Dotted app version shown in حول التطبيق and compared with latest.json
/// (override in `main()` from the build, defaults to pubspec's 1.2.9).
final appVersionProvider = Provider<String>((ref) => '1.3.6');

/// Build number (pubspec `+N`) of the running app; what the update check
/// compares (the visible version was reset to 1.0.0 at build 12, so version
/// names no longer say which build is newer). 0 = unknown (override in `main()`).
final appBuildProvider = Provider<int>((ref) => 0);

/// Result of the latest.json check (re-run with `ref.invalidate`).
final updateStatusProvider = FutureProvider<UpdateResult>((ref) async {
  final shop = ref.watch(shopConfigProvider);
  final r = await ref.watch(updateCheckerProvider).check(shopId: shop.shopId, currentVersion: ref.watch(appVersionProvider), currentBuild: ref.watch(appBuildProvider));
  await ref.read(writeLockProvider)?.noteUpdateResult(r);
  ref.read(knownUpdateProvider.notifier).note(r);
  return r;
});

// ---- data (streams from the contracts) ----

final stockOpeningProvider = StreamProvider<Map<int, double>>((ref) => ref.watch(stockRepoProvider).watchOpening());
final allSalesProvider = StreamProvider<List<Sale>>((ref) => ref.watch(salesRepoProvider).watchSales());
final allPurchasesProvider = StreamProvider<List<Purchase>>((ref) => ref.watch(purchasesRepoProvider).watchPurchases());

final salesOfDayProvider = StreamProvider.family<List<Sale>, String>(
  (ref, day) => ref.watch(salesRepoProvider).watchSales(range: DateRange.day(day)),
);

/// Debt payments received on [day] (feeds the cash close).
final debtPaymentsOfDayProvider = StreamProvider.family<List<DebtPayment>, String>(
  (ref, day) => ref.watch(customersRepoProvider).watchAllDebtPayments(range: DateRange.day(day)),
);

/// Money out on [day] (feeds the cash close).
final purchasesOfDayProvider = StreamProvider.family<List<Purchase>, String>(
  (ref, day) => ref.watch(purchasesRepoProvider).watchPurchases(range: DateRange.day(day)),
);
final scrapOfDayProvider = StreamProvider.family<List<ScrapPurchase>, String>(
  (ref, day) => ref.watch(scrapRepoProvider).watchScrap(range: DateRange.day(day)),
);
final expensesOfDayProvider = StreamProvider.family<List<Expense>, String>(
  (ref, day) => ref.watch(expensesRepoProvider).watchExpenses(range: DateRange.day(day)),
);

final monthExpensesProvider = StreamProvider.family<List<Expense>, String>(
  (ref, ym) => ref.watch(expensesRepoProvider).watchExpenses(range: DateRange.month(ym)),
);

final closeOfDayProvider = StreamProvider.family<CashClose?, String>(
  (ref, day) => ref.watch(cashClosesRepoProvider).watchForDate(day),
);

final membersProvider = StreamProvider<List<Member>>((ref) => ref.watch(membersRepoProvider).watchMembers());
final activityLogProvider = StreamProvider<List<ActivityEntry>>((ref) => ref.watch(activityRepoProvider).watchActivity());

/// When the free (sideloaded) build stops opening; `null` = unknown/paid. Invalidate after renewing.
final freeExpiryProvider = FutureProvider<FreeExpiry?>((ref) => ref.watch(freeVersionServiceProvider).expiry());
