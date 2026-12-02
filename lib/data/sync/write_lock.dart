import 'dart:convert';

import '../../features/settings/data/update_service.dart';
import '../models/common.dart';
import '../watch.dart';
import 'sync_queue.dart';

/// Why data entry is refused on this device (none = writes allowed).
enum WriteLockReason {
  none,

  /// No successful server check for more than [WriteLock.maxOffline].
  offline,

  /// Device clock is more than [WriteLock.clockSkew] before the last check.
  clockRolledBack,

  /// A newer build was published (latest.json) or the server answered GS426.
  outdated;

  bool get locked => this != none;

  String get messageAr => switch (this) {
    offline => WriteLock.offlineMessageAr,
    clockRolledBack => WriteLock.clockMessageAr,
    outdated => WriteLock.outdatedMessageAr,
    none => '',
  };

  /// [DataException.code] of a refused write.
  String get code => 'locked_$name';
}

/// Local write lock: an old or long-disconnected copy of the app stops saving
/// data on the device itself (the server's GS426 guard only bites once the
/// queue reaches it).
///
/// Persisted in the [KeyValueStore] (`write_lock`):
/// * `verified_at` — last real confirmation with the server (sync round-trip,
///   `access_status`, sign-in, or latest.json read with no newer build);
/// * `newer_build` — newest build seen in latest.json, or this build + 1 after
///   a GS426 answer; stays until the installed build reaches it;
/// * `grace_until` — developer grace («مهلة») of the member's shop.
///
/// [FakeBackend.require] asks [refusal] before every local write, so a locked
/// write never touches the cache or the sync queue. The developer is exempt.
class WriteLock {
  WriteLock({required this.store, required this.clock, required this.currentBuild});

  final KeyValueStore store;
  final AppClock clock;

  /// Running build (pubspec `+N`); 0 = unknown.
  final int currentBuild;

  static const maxOffline = Duration(hours: 72);
  static const clockSkew = Duration(hours: 1);
  static const offlineMessageAr = 'ما في اتصال من أكتر من 3 أيام — وصّل النت لتقدر تسجّل';
  static const outdatedMessageAr = 'في نسخة أحدث — لازم تحدّث البرنامج لتقدر تسجّل';
  static const clockMessageAr = 'ساعة الجهاز مو مزبوطة — ظبّطها ووصّل النت لتقدر تسجّل';
  static const _key = 'write_lock';

  DateTime? _verifiedAt;
  int _newerBuild = 0;
  DateTime? _graceUntil;
  final _hub = ChangeHub();

  DateTime? get lastVerifiedAt => _verifiedAt;
  int get newerBuildSeen => _newerBuild;
  DateTime? get graceUntil => _graceUntil;

  /// Loads the saved state. The very first start (e.g. right after updating
  /// from a build without this lock) counts as verified, so the 3 days run
  /// from there instead of locking at once.
  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw != null) {
      try {
        final j = (jsonDecode(raw) as Map).cast<String, Object?>();
        _verifiedAt = dtOrNull(j['verified_at']);
        _newerBuild = (j['newer_build'] as num?)?.toInt() ?? 0;
        _graceUntil = dtOrNull(j['grace_until']);
      } catch (_) {}
    }
    if (_verifiedAt == null) {
      _verifiedAt = clock.now();
      await _save();
    }
  }

  Future<void> _save() => store.write(
    _key,
    jsonEncode({
      'verified_at': _verifiedAt?.toUtc().toIso8601String(),
      'newer_build': _newerBuild,
      'grace_until': _graceUntil?.toUtc().toIso8601String(),
    }),
  );

  Future<void> _change(void Function() f, {bool always = false}) async {
    final before = reason;
    f();
    await _save();
    if (always || reason != before) _hub.notify();
  }

  /// Emits the current reason now and whenever a mark changes it.
  Stream<WriteLockReason> watch() => _hub.watch(() => reason);

  WriteLockReason get reason => reasonAt(clock.now());

  WriteLockReason reasonAt(DateTime now) {
    final grace = _graceUntil != null && now.isBefore(_graceUntil!);
    if (!grace && _newerBuild > currentBuild) return WriteLockReason.outdated;
    final v = _verifiedAt;
    if (v == null) return WriteLockReason.none;
    if (now.isBefore(v.subtract(clockSkew))) return WriteLockReason.clockRolledBack;
    if (now.difference(v) > maxOffline && !grace) return WriteLockReason.offline;
    return WriteLockReason.none;
  }

  bool get locked => reason.locked;

  /// Developer grace running now (and the clock not rolled back before the
  /// last check): the license offline lock and the «تحديث مطلوب» gate step
  /// aside too.
  bool get graceActive {
    final now = clock.now(), g = _graceUntil, v = _verifiedAt;
    if (g == null || !now.isBefore(g)) return false;
    return v == null || !now.isBefore(v.subtract(clockSkew));
  }

  /// [graceUntil] when [graceActive], else null.
  DateTime? get activeGraceUntil => graceActive ? _graceUntil : null;

  /// The exception a refused write throws (null = allowed).
  DataException? refusal({bool exempt = false}) {
    if (exempt) return null;
    final r = reason;
    return r.locked ? DataException(r.code, r.messageAr) : null;
  }

  /// A real server round-trip just succeeded.
  Future<void> markVerified() => _change(() => _verifiedAt = clock.now());

  /// latest.json names [build] (newer than this one).
  Future<void> markNewerBuild(int build) =>
      _change(() => _newerBuild = build > _newerBuild ? build : _newerBuild);

  /// The server refused a write with GS426 (this build is below min_build).
  Future<void> markUpdateRequired() => markNewerBuild(currentBuild + 1);

  /// Developer grace of the member's shop (null = none).
  Future<void> setGrace(DateTime? until) async {
    if (until == _graceUntil) return;
    await _change(() => _graceUntil = until, always: true); // gates re-read graceActive
  }

  /// Applies an update check: up to date (latest.json read, nothing newer)
  /// counts as verified and clears a stale «newer build» (e.g. a withdrawn
  /// release); a newer build locks writes until it is installed. A failed
  /// check changes nothing.
  Future<void> noteUpdateResult(UpdateResult r) async {
    switch (r) {
      case UpToDate():
        await _change(() {
          _verifiedAt = clock.now();
          _newerBuild = 0;
        });
      case UpdateAvailable(:final info):
        await markNewerBuild(info.build > currentBuild ? info.build : currentBuild + 1);
      case UpdateUnknown():
        break;
    }
  }

  Future<void> dispose() => _hub.dispose();
}
