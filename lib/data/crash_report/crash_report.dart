/// «تقارير الأعطال» (2026-12-13, REFERENCE §24): errors that happen in the
/// shop app are kept on the device and sent to the developer's hub
/// «قاعدة البيانات» when online.
///
/// Privacy (§15): only the error type, a cleaned message (digits and emails
/// removed), the first stack lines, the app version and the platform leave
/// the device. Never a sale, a customer, an amount or a user name.
///
/// Stage 1 (§23): logic + fake sink only. The hub wire is a separate step.
library;

import 'dart:async';
import 'dart:convert';

import '../sync/sync_queue.dart' show KeyValueStore;

/// One kind of error (same type + same place in the code), with how many
/// times it happened.
class CrashReport {
  const CrashReport({
    required this.fingerprint,
    required this.kind,
    required this.message,
    required this.stack,
    required this.appVersion,
    required this.appBuild,
    required this.platform,
    required this.firstAt,
    required this.lastAt,
    this.count = 1,
  });

  final String fingerprint;
  final String kind;
  final String message;
  final String stack;
  final String appVersion;
  final int appBuild;
  final String platform;
  final DateTime firstAt;
  final DateTime lastAt;
  final int count;

  CrashReport bump(DateTime at) => CrashReport(
    fingerprint: fingerprint,
    kind: kind,
    message: message,
    stack: stack,
    appVersion: appVersion,
    appBuild: appBuild,
    platform: platform,
    firstAt: firstAt,
    lastAt: at,
    count: count + 1,
  );

  Map<String, Object?> toJson() => {
    'fingerprint': fingerprint,
    'kind': kind,
    'message': message,
    'stack': stack,
    'app_version': appVersion,
    'app_build': appBuild,
    'platform': platform,
    'first_at': firstAt.toUtc().toIso8601String(),
    'last_at': lastAt.toUtc().toIso8601String(),
    'count': count,
  };

  factory CrashReport.fromJson(Map<String, Object?> j) => CrashReport(
    fingerprint: '${j['fingerprint']}',
    kind: '${j['kind'] ?? ''}',
    message: '${j['message'] ?? ''}',
    stack: '${j['stack'] ?? ''}',
    appVersion: '${j['app_version'] ?? ''}',
    appBuild: (j['app_build'] as num?)?.toInt() ?? 0,
    platform: '${j['platform'] ?? ''}',
    firstAt: DateTime.parse('${j['first_at']}'),
    lastAt: DateTime.parse('${j['last_at']}'),
    count: (j['count'] as num?)?.toInt() ?? 1,
  );
}

/// Where reports go. Throws when it could not deliver (kept for next time).
abstract interface class CrashSink {
  Future<void> send(String shopId, List<CrashReport> reports);
}

/// Demo / tests: keeps what was "sent" in memory.
class FakeCrashSink implements CrashSink {
  final List<CrashReport> received = [];
  bool online = true;
  @override
  Future<void> send(String shopId, List<CrashReport> reports) async {
    if (!online) throw StateError('offline');
    received.addAll(reports);
  }
}

/// Longest message kept (after cleaning).
const crashMessageMax = 300;

/// Stack lines kept.
const crashStackLines = 8;

/// New kinds of error accepted per hour (repeats only raise a counter).
const crashNewPerHour = 20;

/// Kinds kept on the device while offline (oldest dropped first).
const crashMaxPending = 50;

final _email = RegExp(r'[\w.+-]+@[\w-]+(\.[\w-]+)+');
final _digits = RegExp(r'\d+');
final _spaces = RegExp(r'\s+');

/// Removes anything that could be shop data from an error message:
/// emails and every number (amounts, weights, phones, ids).
String cleanCrashMessage(String raw) {
  var s = raw.replaceAll(_email, '<email>').replaceAll(_digits, '#').replaceAll(_spaces, ' ').trim();
  if (s.length > crashMessageMax) s = '${s.substring(0, crashMessageMax)}…';
  return s;
}

/// First [crashStackLines] non-empty lines. Stack lines hold only code
/// places (file:line), never data.
String trimCrashStack(String raw) =>
    raw.split('\n').map((l) => l.trimRight()).where((l) => l.trim().isNotEmpty).take(crashStackLines).join('\n');

/// Same error type + same first 3 code places = same kind (FNV-1a, hex).
String crashFingerprint(String kind, String stack) {
  final key = '$kind|${stack.split('\n').take(3).join('|')}';
  var h = 0x811c9dc5;
  for (final c in utf8.encode(key)) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// Collects errors on the device and sends them when it can.
/// Never throws: a broken reporter must not break the shop app.
class CrashReporter {
  CrashReporter({
    required this.store,
    required this.sink,
    required this.shopId,
    required this.appVersion,
    required this.appBuild,
    required this.platform,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final KeyValueStore store;
  final CrashSink sink;
  final String shopId;
  final String appVersion;
  final int appBuild;
  final String platform;
  final DateTime Function() _now;

  static const _key = 'crash_reports';

  /// Not yet delivered, by fingerprint (insertion order = oldest first).
  final Map<String, CrashReport> pending = {};
  final List<DateTime> _recentNew = [];
  bool _loaded = false;
  bool _sending = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await store.read(_key);
      if (raw == null) return;
      for (final r in (jsonDecode(raw) as List)) {
        final c = CrashReport.fromJson((r as Map).cast());
        pending[c.fingerprint] = c;
      }
    } catch (_) {
      pending.clear();
    }
  }

  Future<void> _save() async {
    try {
      await store.write(_key, jsonEncode([for (final c in pending.values) c.toJson()]));
    } catch (_) {}
  }

  /// Records one error. Returns false when it was dropped (hourly limit).
  Future<bool> record(Object error, StackTrace? stack) async {
    try {
      await load();
      final now = _now();
      final kind = error.runtimeType.toString();
      final st = trimCrashStack(stack?.toString() ?? '');
      final fp = crashFingerprint(kind, st);
      final old = pending[fp];
      if (old != null) {
        pending[fp] = old.bump(now);
      } else {
        _recentNew.removeWhere((t) => now.difference(t) >= const Duration(hours: 1));
        if (_recentNew.length >= crashNewPerHour) return false;
        _recentNew.add(now);
        pending[fp] = CrashReport(
          fingerprint: fp,
          kind: kind,
          message: cleanCrashMessage(error.toString()),
          stack: st,
          appVersion: appVersion,
          appBuild: appBuild,
          platform: platform,
          firstAt: now,
          lastAt: now,
        );
        while (pending.length > crashMaxPending) {
          pending.remove(pending.keys.first);
        }
      }
      await _save();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sends everything pending. Returns how many kinds were delivered
  /// (0 when offline: they stay for next time).
  Future<int> flush() async {
    if (_sending) return 0;
    _sending = true;
    try {
      await load();
      if (pending.isEmpty) return 0;
      final batch = pending.values.toList();
      await sink.send(shopId, batch);
      for (final c in batch) {
        // A repeat that came in while sending stays pending.
        if (identical(pending[c.fingerprint], c)) pending.remove(c.fingerprint);
      }
      await _save();
      return batch.length;
    } catch (_) {
      return 0;
    } finally {
      _sending = false;
    }
  }
}
