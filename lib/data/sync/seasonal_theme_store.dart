import 'dart:convert';

import '../watch.dart';
import 'sync_queue.dart';

/// Seasonal theme of this device's shop.
class SeasonalThemeState {
  const SeasonalThemeState({this.active, this.enabled = true});

  /// Theme id the developer switched on for the shop ('winter'), from
  /// `access_status`; null = none (no switch, no theme).
  final String? active;

  /// Local «ثلج» switch of this device (default on).
  final bool enabled;

  /// Theme to draw right now: [active] while the local switch is on.
  String? get shown => enabled ? active : null;

  @override
  bool operator ==(Object other) => other is SeasonalThemeState && other.active == active && other.enabled == enabled;
  @override
  int get hashCode => Object.hash(active, enabled);
}

/// Keeps the shop's active theme (last server answer, so it works offline)
/// and the device's on/off switch, persisted under `seasonal_theme`.
class SeasonalThemeStore {
  SeasonalThemeStore(this.store);

  /// In-memory store (demo / tests).
  SeasonalThemeStore.memory() : store = MemoryStore();

  final KeyValueStore store;
  static const _key = 'seasonal_theme';

  SeasonalThemeState _s = const SeasonalThemeState();
  final _hub = ChangeHub();

  SeasonalThemeState get current => _s;
  Stream<SeasonalThemeState> watch() => _hub.watch(() => _s);

  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw == null) return;
    try {
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      final a = j['active'];
      _s = SeasonalThemeState(active: a is String && a.isNotEmpty ? a : null, enabled: j['enabled'] != false);
      _hub.notify();
    } catch (_) {}
  }

  Future<void> _set(SeasonalThemeState s) async {
    if (s == _s) return;
    _s = s;
    _hub.notify();
    await store.write(_key, jsonEncode({'active': s.active, 'enabled': s.enabled}));
  }

  /// Server answer (`access_status.active_theme`): null when the developer
  /// ended it. A newly started theme begins with the switch on again.
  Future<void> setActive(String? id) {
    final a = (id == null || id.trim().isEmpty) ? null : id.trim();
    return _set(SeasonalThemeState(active: a, enabled: a == _s.active ? _s.enabled : true));
  }

  /// The device's «ثلج» switch.
  Future<void> setEnabled(bool on) => _set(SeasonalThemeState(active: _s.active, enabled: on));
}
