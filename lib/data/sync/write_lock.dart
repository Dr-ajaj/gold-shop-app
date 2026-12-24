import 'dart:convert';

import 'package:gold_core/gold_core.dart' show tx;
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

  /// A REQUIRED build was published (latest.json `min_build` above this
  /// build) or the server answered GS426. An optional newer build never locks.
  outdated,

  /// «قاعدة البيانات» (the developer's hub) says the developer was removed
  /// from this shop's Supabase project (decision 2026-12-09). Read-only until
  /// the developer is restored. No grace bypasses it (the shop's own server,
  /// where the grace lives, is in the owner's hands).
  devAccess;

  bool get locked => this != none;

  String get messageAr => switch (this) {
    offline => WriteLock.offlineMessageAr,
    clockRolledBack => WriteLock.clockMessageAr,
    outdated => WriteLock.outdatedMessageAr,
    devAccess => WriteLock.devAccessMessageAr,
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
///   `access_status`, sign-in, or latest.json read with no required build);
/// * `required_build` — highest REQUIRED build seen (latest.json `min_build`,
///   or this build + 1 after a GS426 answer); stays until the installed build
///   reaches it. Optional releases (newer `build`, same `min_build`) never set
///   it. Read from the older `newer_build` key when that is all there is;
/// * `grace_until` — developer grace («مهلة») of the member's shop;
/// * `dev_access_locked` / `hub_verified_at` — last answer of the developer's
///   hub (`shop_gate`), only when the shop has a hub ([hubEnabled]). The hub
///   not answering for more than [maxOffline] locks too, grace or not.
///
/// [FakeBackend.require] asks [refusal] before every local write, so a locked
/// write never touches the cache or the sync queue. The developer is exempt.
class WriteLock {
  WriteLock({required this.store, required this.clock, required this.currentBuild, this.hubEnabled = false});

  final KeyValueStore store;
  final AppClock clock;

  /// Running build (pubspec `+N`); 0 = unknown.
  final int currentBuild;

  /// The shop is watched by the developer's hub (shop.json `hub_url`).
  final bool hubEnabled;

  /// Offline limit (decision 2026-12-09, REFERENCE §19: 10 days, was 3).
  static const maxOffline = Duration(days: 10);
  static const clockSkew = Duration(hours: 1);
  static String get offlineMessageAr => tx('لا يوجد اتصال منذ أكثر من 10 أيام — اتصل بالإنترنت لتتمكن من التسجيل', 'لا يوجد اتصال منذ أكثر من 10 أيام — اتصل بالإنترنت لتتمكن من التسجيل');
  static String get outdatedMessageAr => tx('يتوفر إصدار أحدث — حدّث التطبيق لتتمكن من التسجيل', 'توجد نسخة أحدث — يجب تحديث التطبيق لتتمكن من التسجيل');
  static String get clockMessageAr => tx('ساعة الجهاز غير صحيحة — اضبطها واتصل بالإنترنت لتتمكن من التسجيل', 'ساعة الجهاز غير صحيحة — اضبطها واتصل بالإنترنت لتتمكن من التسجيل');
  static String get devAccessMessageAr => tx('التطبيق للقراءة فقط — أُزيل وصول المطوّر إلى الخادم، تواصل مع المطوّر', 'التطبيق للقراءة فقط — أُلغي وصول المطوّر إلى الخادم، تواصل مع المطوّر');
  static const _key = 'write_lock';

  DateTime? _verifiedAt;
  int _requiredBuild = 0;
  DateTime? _graceUntil;
  bool _devAccessLocked = false;
  DateTime? _hubVerifiedAt;
  final _hub = ChangeHub();

  DateTime? get lastVerifiedAt => _verifiedAt;
  /// Highest required build (`min_build`) seen; 0 = none.
  int get requiredBuildSeen => _requiredBuild;
  DateTime? get graceUntil => _graceUntil;
  bool get devAccessLocked => _devAccessLocked;

  bool _viewOnly = false;

  /// «فتح للقراءة فقط» on the offline license screen: every write is refused
  /// until a server check succeeds. Not persisted.
  bool get viewOnly => _viewOnly;
  void setViewOnly(bool on) {
    if (on == _viewOnly) return;
    _viewOnly = on;
    _hub.notify();
  }
  DateTime? get hubVerifiedAt => _hubVerifiedAt;

  /// Loads the saved state. The very first start (e.g. right after updating
  /// from a build without this lock) counts as verified, so the 3 days run
  /// from there instead of locking at once.
  Future<void> load() async {
    final raw = await store.read(_key);
    if (raw != null) {
      try {
        final j = (jsonDecode(raw) as Map).cast<String, Object?>();
        _verifiedAt = dtOrNull(j['verified_at']);
        // `newer_build` (≤ v1.2.9 installs) was always a required build.
        _requiredBuild = ((j['required_build'] ?? j['newer_build']) as num?)?.toInt() ?? 0;
        _graceUntil = dtOrNull(j['grace_until']);
        _devAccessLocked = j['dev_access_locked'] == true;
        _hubVerifiedAt = dtOrNull(j['hub_verified_at']);
      } catch (_) {}
    }
    if (_verifiedAt == null || (hubEnabled && _hubVerifiedAt == null)) {
      _verifiedAt ??= clock.now();
      if (hubEnabled) _hubVerifiedAt ??= clock.now();
      await _save();
    }
  }

  Future<void> _save() => store.write(
    _key,
    jsonEncode({
      'verified_at': _verifiedAt?.toUtc().toIso8601String(),
      'required_build': _requiredBuild,
      'grace_until': _graceUntil?.toUtc().toIso8601String(),
      'dev_access_locked': _devAccessLocked,
      'hub_verified_at': _hubVerifiedAt?.toUtc().toIso8601String(),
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
    if (_viewOnly) return WriteLockReason.offline;
    if (hubEnabled) {
      if (_devAccessLocked) return WriteLockReason.devAccess;
      final h = _hubVerifiedAt;
      if (h != null && now.isBefore(h.subtract(clockSkew))) return WriteLockReason.clockRolledBack;
      if (h != null && now.difference(h) > maxOffline) return WriteLockReason.offline;
    }
    final grace = _graceUntil != null && now.isBefore(_graceUntil!);
    if (!grace && _requiredBuild > currentBuild) return WriteLockReason.outdated;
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

  /// latest.json requires [build] (its `min_build`, above this one).
  Future<void> markRequiredBuild(int build) =>
      _change(() => _requiredBuild = build > _requiredBuild ? build : _requiredBuild);

  /// The server refused a write with GS426 (this build is below min_build).
  Future<void> markUpdateRequired() => markRequiredBuild(currentBuild + 1);

  /// The hub answered `shop_gate`: [locked] = developer removed from the
  /// shop's Supabase. Counts as a hub verification either way.
  Future<void> markHub({required bool locked}) => _change(() {
    _devAccessLocked = locked;
    _hubVerifiedAt = clock.now();
  });

  /// Developer grace of the member's shop (null = none).
  Future<void> setGrace(DateTime? until) async {
    if (until == _graceUntil) return;
    await _change(() => _graceUntil = until, always: true); // gates re-read graceActive
  }

  /// Applies an update check: up to date, or only an OPTIONAL newer build
  /// (latest.json read, this build ≥ its `min_build`), counts as verified and
  /// clears a stale required build (e.g. a withdrawn release); a REQUIRED
  /// build (`min_build` above this one) locks writes until it is installed.
  /// A failed check changes nothing.
  Future<void> noteUpdateResult(UpdateResult r) async {
    switch (r) {
      case UpdateAvailable(:final info) when info.mandatory:
        final need = info.requiredBuild;
        await markRequiredBuild(need > currentBuild ? need : currentBuild + 1);
      case UpToDate() || UpdateAvailable():
        await _change(() {
          _verifiedAt = clock.now();
          _requiredBuild = 0;
        });
      case UpdateUnknown():
        break;
    }
  }

  Future<void> dispose() => _hub.dispose();
}
