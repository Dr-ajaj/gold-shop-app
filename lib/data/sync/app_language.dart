import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../models/home_shop.dart' show HomeShop;
import '../models/settings.dart' show DisplayCurrency, DisplayCurrencyX, ShopSettings;
import '../showcase.dart' show saudiModeProvider;
import 'feature_store.dart';
import 'sync_queue.dart';

/// Language of the app on this device: Arabic, or English where the shop has
/// «لغة التطبيق». Every employee chooses on their own phone; it is not sent to
/// the server and stays after signing out.
abstract final class AppLanguage {
  static const _key = 'app_language';
  static KeyValueStore _store = MemoryStore();

  /// The choice, also while the shop has the switch closed.
  static final english = ValueNotifier<bool>(false);

  static Future<void> load(KeyValueStore store) async {
    _store = store;
    english.value = await store.read(_key) == 'en';
  }

  static Future<void> choose({required bool toEnglish}) {
    english.value = toEnglish;
    return _store.write(_key, toEnglish ? 'en' : 'ar');
  }
}

/// The shop has the language row (Saudi shops, switch «لغة التطبيق»).
final languageOpenProvider = Provider<bool>(
  // English is the Saudi market's; the Syrian one keeps the shop's Arabic (§74).
  (ref) =>
      ref.watch(saudiModeProvider) &&
      ref.watch(featureOpenProvider(Features.language)) &&
      (!HomeShop.saudi || ref.watch(shopSettingsProvider.select((s) => (s.value ?? const ShopSettings()).displayCurrency)) != DisplayCurrency.syp),
);

/// English is shown now.
final englishProvider = Provider<bool>((ref) {
  void changed() => ref.invalidateSelf();
  AppLanguage.english.addListener(changed);
  ref.onDispose(() => AppLanguage.english.removeListener(changed));
  return AppLanguage.english.value && ref.watch(languageOpenProvider);
});
