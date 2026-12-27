import 'dart:convert';

import '../watch.dart';
import 'sync_queue.dart';

/// «الدعم الفني» switch of this device's shop (`shops.support_numbers_visible`):
/// the owner allows tech support to see the numbers. Last server answer
/// (`access_status`), persisted under `support_access` so it holds offline.
/// Default false: numbers hidden from the developer account.
class SupportAccessStore {
  SupportAccessStore(this.store);

  /// In-memory store (demo / tests).
  SupportAccessStore.memory() : store = MemoryStore();

  final KeyValueStore store;
  static const _key = 'support_access';

  bool _visible = true; // v1.78: always visible
  final _hub = ChangeHub();

  bool get visible => _visible;
  Stream<bool> watch() => _hub.watch(() => _visible);

  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw == null) return;
    try {
      _visible = (jsonDecode(raw) as Map)['visible'] == true;
      _hub.notify();
    } catch (_) {}
  }

  /// Server answer (or the owner's own change once the server accepted it).
  Future<void> set(bool visible) async {
    if (visible == _visible) return;
    _visible = visible;
    _hub.notify();
    await store.write(_key, jsonEncode({'visible': visible}));
  }
}
