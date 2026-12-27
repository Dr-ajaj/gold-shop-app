/// Puts an encrypted copy back on a new, empty server (v171, REFERENCE §49).
library;

import '../models/common.dart';
import '../models/sale.dart';
import 'backup_crypto.dart';

const _tables = ['customers', 'customer_debts', 'debt_payments', 'purchases', 'expenses', 'cash_closes', 'scrap_purchases', 'workshops', 'workshop_moves', 'shop_orders', 'display_pieces', 'sale_drafts'];

/// The copy's content as the rows `restore_shop` takes. Nothing is worked out
/// again: every number goes as it was saved.
///
/// Left out on purpose: the last gold prices (fetched again) and the staff
/// (each one joins with an account on the new server, then is given his branch).
Map<String, Object?> restorePayload(Map<String, Object?> data) {
  List<Map<String, Object?>> rows(String t) => [for (final r in (data[t] as List? ?? const [])) (r as Map).cast()];
  return {
    'rows': {
      for (final t in _tables) t: rows(t),
      // Known from v187 on; an older server refuses a name it does not know.
      for (final t in const ['customer_occasions', 'price_targets', 'show_links', 'branches', 'branch_of', 'branch_stock', 'opening_edits', 'transfers']) if (rows(t).isNotEmpty) t: rows(t),
      'sales': [for (final r in rows('sales')) {...r}..remove('payments')..remove('rate')..remove('created_by_email')],
      'sale_payments': [for (final r in rows('sales')) for (final p in Sale.fromJson(r).paymentRows('')) p..remove('shop_id')],
      'stock_opening': [for (final e in (data['stock'] as Map? ?? const {}).entries) {'karat': int.parse('${e.key}'), 'grams': numOr0(e.value)}],
      'shop_settings': [for (final e in (data['settings'] as Map? ?? const {}).entries) if (e.value != null) {'key': '${e.key}', 'value': e.value}],
    },
    'people': {for (final m in rows('members')) if (m['user_id'] != null) '${m['user_id']}': '${m['email']}'},
  };
}

/// Offered to the owner while the shop holds nothing yet.
class ShopRestore {
  ShopRestore({required this.shopId, required this.available, required this.send});

  /// shop.json `shop_id`: a copy of another shop is refused.
  final String shopId;
  final bool Function() available;
  final Future<void> Function(Map<String, Object?> data) send;

  Future<void> run(OpenedBackup copy) {
    if (copy.shop != shopId) throw const DataException('other_shop', 'هذه النسخة تخص محلاً آخر');
    return send(copy.data);
  }
}
