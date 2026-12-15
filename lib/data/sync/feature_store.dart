import 'dart:convert';

import '../watch.dart';
import 'sync_queue.dart';

/// «مفاتيح الأدوات» (v145, REFERENCE §26): the new tools open for this
/// device's shop. Last server answer (`my_features`), persisted under
/// `features` so it holds offline. Default: nothing open, so every new tool
/// stays locked and hidden until the server says otherwise.
///
/// Offline the app keeps working on the last answer; the existing
/// [WriteLock] (10 days, clock guard) stops data entry when the device has
/// not reached the server for too long, and the next answer applies every
/// change at once.
class FeatureStore {
  FeatureStore(this.store);

  /// In-memory store (demo / tests).
  FeatureStore.memory() : store = MemoryStore();

  final KeyValueStore store;
  static const _key = 'features';

  Set<String> _open = const {};
  DateTime? _fetchedAt;
  final _hub = ChangeHub();

  /// Keys of the open tools.
  Set<String> get open => _open;

  /// When the server last answered (device clock); null = never.
  DateTime? get fetchedAt => _fetchedAt;

  bool isOpen(String key) => _open.contains(key);
  Stream<Set<String>> watch() => _hub.watch(() => _open);

  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw == null) return;
    try {
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      _open = {...((j['open'] as List?) ?? const []).whereType<String>()};
      _fetchedAt = DateTime.tryParse('${j['fetched_at']}');
      _hub.notify();
    } catch (_) {}
  }

  /// Tests / demo preview: open [keys] without a server answer.
  void openForDemo(Set<String> keys) {
    _open = {...keys};
    _hub.notify();
  }

  /// A `my_features` answer: `{"open": [...], ...}`. Anything unreadable is
  /// ignored (the last answer stays).
  Future<void> apply(Object? answer, {required DateTime now}) async {
    if (answer is! Map) return;
    final list = answer['open'];
    if (list is! List) return;
    final next = {...list.whereType<String>()};
    final changed = next.length != _open.length || !next.containsAll(_open);
    _open = next;
    _fetchedAt = now;
    if (changed) _hub.notify();
    await store.write(_key, jsonEncode({'open': next.toList()..sort(), 'fetched_at': now.toUtc().toIso8601String()}));
  }
}

/// Feature keys (public.features). A tool is shown only when its key is open.
abstract final class Features {
  static const scrap = 'scrap';
  static const workshop = 'workshop';
  static const customOrders = 'custom_orders';
  static const repairs = 'repairs';
  static const priceAlerts = 'price_alerts';
}
