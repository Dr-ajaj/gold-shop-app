import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/data/sync/sync_queue.dart' show KeyValueStore, MemoryStore;

/// The desktop side rail folded to icons, kept on this device (not sent to
/// the server, stays after signing out).
abstract final class RailPrefs {
  static const _key = 'rail_collapsed';
  static KeyValueStore _store = MemoryStore();

  static final collapsed = ValueNotifier<bool>(false);

  static Future<void> load(KeyValueStore store) async {
    _store = store;
    collapsed.value = await store.read(_key) == '1';
  }

  static Future<void> toggle() {
    collapsed.value = !collapsed.value;
    return _store.write(_key, collapsed.value ? '1' : '0');
  }
}
