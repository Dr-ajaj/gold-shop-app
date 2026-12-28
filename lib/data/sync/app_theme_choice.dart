import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/home_shop.dart' show HomeShop;
import 'sync_queue.dart';

/// «الثيم» of this device: light (the default) or the shop's night palette.
/// Every phone chooses on its own; it is not sent to the server and stays
/// after signing out (like the language).
abstract final class AppThemeChoice {
  static const key = 'app_theme';
  static KeyValueStore _store = MemoryStore();

  static final dark = ValueNotifier<bool>(false);

  static Future<void> load(KeyValueStore store) async {
    _store = store;
    dark.value = await store.read(key) == 'dark';
  }

  static Future<void> choose({required bool toDark}) {
    dark.value = toDark;
    return _store.write(key, toDark ? 'dark' : 'light');
  }
}

/// The night palette shows now (the Saudi base app only; Dar Dahab keeps its
/// one light look).
final darkThemeProvider = Provider<bool>((ref) {
  void changed() => ref.invalidateSelf();
  AppThemeChoice.dark.addListener(changed);
  ref.onDispose(() => AppThemeChoice.dark.removeListener(changed));
  return HomeShop.saudi && AppThemeChoice.dark.value;
});
