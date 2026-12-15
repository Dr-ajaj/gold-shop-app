import 'dart:convert';

import '../watch.dart';
import 'sync_queue.dart';

/// One «شو الجديد» entry: a short video explaining one release.
class WhatsNewItem {
  const WhatsNewItem({required this.version, required this.build, this.titleAr = '', this.videoUrl});

  /// Dotted version of the release (e.g. 1.3.19).
  final String version;

  /// Build number (pubspec `+N`) the entry belongs to.
  final int build;

  /// One Arabic line under the title.
  final String titleAr;

  /// Video address; null = the default one on the shop's download page.
  final String? videoUrl;

  /// Reads one server / stored row; null when unreadable.
  static WhatsNewItem? tryParse(Object? j) {
    if (j is! Map) return null;
    final version = j['version'];
    final build = j['build'];
    if (version is! String || version.trim().isEmpty) return null;
    if (build is! num || build <= 0 || build != build.roundToDouble()) return null;
    final title = j['title_ar'];
    final url = j['video_url'];
    return WhatsNewItem(
      version: version.trim(),
      build: build.toInt(),
      titleAr: title is String ? title : '',
      videoUrl: url is String && url.trim().isNotEmpty ? url.trim() : null,
    );
  }

  Map<String, Object?> toJson() => {'version': version, 'build': build, 'title_ar': titleAr, 'video_url': videoUrl};
}

/// Snapshot of the store: entries (build desc) + builds already watched.
class WhatsNewState {
  const WhatsNewState({this.items = const [], this.seen = const {}});
  final List<WhatsNewItem> items;
  final Set<int> seen;
}

/// «شو الجديد»: release videos offered to this device's shop. Last server
/// answer (`my_whats_new`), persisted under `whats_new` so it holds offline,
/// plus the builds whose video the user already closed. Default: nothing.
class WhatsNewStore {
  WhatsNewStore(this.store);

  /// In-memory store (demo / tests).
  WhatsNewStore.memory() : store = MemoryStore();

  final KeyValueStore store;
  static const _key = 'whats_new';

  List<WhatsNewItem> _items = const [];
  Set<int> _seen = const {};
  final _hub = ChangeHub();

  /// Entries, newest build first.
  List<WhatsNewItem> get items => _items;

  /// Builds whose video was watched / closed on this device.
  Set<int> get seen => _seen;

  WhatsNewState get state => WhatsNewState(items: _items, seen: _seen);
  Stream<WhatsNewState> watch() => _hub.watch(() => state);

  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw == null) return;
    try {
      final j = (jsonDecode(raw) as Map).cast<String, Object?>();
      _items = _sorted(((j['items'] as List?) ?? const []).map(WhatsNewItem.tryParse).whereType<WhatsNewItem>());
      _seen = {...((j['seen'] as List?) ?? const []).whereType<num>().map((n) => n.toInt())};
      _hub.notify();
    } catch (_) {}
  }

  /// Tests / demo preview: show [items] without a server answer.
  void seedForDemo(List<WhatsNewItem> items) {
    _items = _sorted(items);
    _hub.notify();
  }

  /// A `my_whats_new` answer: `{"items": [...]}`. Anything unreadable is
  /// ignored (the last answer stays); unreadable rows inside are skipped.
  Future<void> apply(Object? answer) async {
    if (answer is! Map) return;
    final list = answer['items'];
    if (list is! List) return;
    _items = _sorted(list.map(WhatsNewItem.tryParse).whereType<WhatsNewItem>());
    _hub.notify();
    await _save();
  }

  /// The user watched / closed the video of [build]: never offered again.
  Future<void> markSeen(int build) async {
    if (_seen.contains(build)) return;
    _seen = {..._seen, build};
    _hub.notify();
    await _save();
  }

  Future<void> _save() => store.write(_key, jsonEncode({'items': [for (final i in _items) i.toJson()], 'seen': _seen.toList()..sort()}));

  static List<WhatsNewItem> _sorted(Iterable<WhatsNewItem> it) {
    final byBuild = <int, WhatsNewItem>{};
    for (final i in it) {
      byBuild.putIfAbsent(i.build, () => i);
    }
    return byBuild.values.toList()..sort((a, b) => b.build.compareTo(a.build));
  }
}
