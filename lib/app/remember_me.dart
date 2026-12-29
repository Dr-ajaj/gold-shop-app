import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/data/sync/sync_queue.dart' show KeyValueStore, MemoryStore;

/// «تذكّرني» on the sign-in form, kept on this device. Off: the next start of
/// the app opens on the sign-in screen again (the session is not kept).
abstract final class RememberMe {
  static const _key = 'remember_me';
  static KeyValueStore _store = MemoryStore();

  static final on = ValueNotifier<bool>(true);

  static Future<void> load(KeyValueStore store) async {
    _store = store;
    on.value = await store.read(_key) != '0';
  }

  static Future<void> set(bool value) {
    on.value = value;
    return _store.write(_key, value ? '1' : '0');
  }
}
