import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';

/// The server's own texts (the end-of-day message, the price alerts, the
/// link pages: v198, v200) follow the currency kept in the shop's settings.
/// A Saudi-base shop that never chose one keeps the one it shows, once.
void keepShopCurrency(WidgetRef ref) {
  final prefs = ref.read(shopSettingsProvider).value;
  if (!HomeShop.saudi || prefs == null || prefs.extra['display_currency'] != null) return;
  unawaited(ref.read(settingsRepoProvider).save(prefs.withDisplayCurrency(prefs.displayCurrency)).catchError((Object e) => debugPrint('currency: $e')));
}
