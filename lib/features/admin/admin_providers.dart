import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';

/// Shops with their license (developer only). Invalidate after changes.
final adminShopsProvider = FutureProvider.autoDispose<List<ShopLicense>>((ref) => ref.watch(adminRepoProvider).shops());

final adminMembersProvider = FutureProvider.autoDispose.family<List<AdminMember>, String>(
  (ref, shopId) => ref.watch(adminRepoProvider).members(shopId),
);

final adminPendingProvider = FutureProvider.autoDispose<List<PendingUser>>((ref) => ref.watch(adminRepoProvider).pendingUsers());

final adminUnconfirmedProvider = FutureProvider.autoDispose<List<UnconfirmedUser>>((ref) => ref.watch(adminRepoProvider).unconfirmedUsers());

/// «المتصلين» (developer only).
final adminPresenceProvider = FutureProvider.autoDispose<List<PresenceEntry>>((ref) => ref.watch(adminRepoProvider).presence());

final adminAuthEventsProvider = FutureProvider.autoDispose.family<List<AuthEvent>, AuthEventFilter>(
  (ref, f) => ref.watch(adminRepoProvider).authEvents(f),
);

/// `yyyy-MM-dd HH:mm` in device time.
String adminDateTime(DateTime? d) {
  if (d == null) return '—';
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// `yyyy-MM-dd` in device time.
String adminDate(DateTime? d) => d == null ? '—' : adminDateTime(d).substring(0, 10);

/// Tag text for a license as of [now].
String licenseStatusAr(LicenseInfo l, DateTime now) {
  final chk = evaluateLicense(l, checkedAt: now, now: now);
  return switch (chk.verdict) {
    LicenseVerdict.suspended => 'موقوف',
    LicenseVerdict.paused => 'موقوف مؤقتاً',
    LicenseVerdict.expired => 'منتهي',
    LicenseVerdict.expiringSoon => 'بينتهي بعد ${chk.daysLeft} يوم',
    _ => 'فعّال',
  };
}
