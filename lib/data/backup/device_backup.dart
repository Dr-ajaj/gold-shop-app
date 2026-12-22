/// The daily encrypted copy kept on the device. One copy per day, the last
/// [keepDays] days; an old copy is removed only after the new one was written
/// and read back.
library;

import 'dart:convert';

import 'backup_crypto.dart';
import 'backup_vault_base.dart';

const _config = 'config.json';
const _prefix = 'copy_';

class BackupCopy {
  const BackupCopy(this.name, this.at);
  final String name;

  /// Device local time the copy was written.
  final DateTime at;
}

class BackupStatus {
  const BackupStatus({required this.enabled, required this.copies, this.lastExport});
  final bool enabled;

  /// Newest first.
  final List<BackupCopy> copies;
  final DateTime? lastExport;

  /// A week without saving a copy outside the app.
  bool exportDue(DateTime now) => enabled && copies.isNotEmpty && (lastExport == null || now.difference(lastExport!).inDays >= 7);
}

class DeviceBackup {
  DeviceBackup({
    required this.vault,
    required this.shopId,
    required this.snapshot,
    DateTime Function()? now,
    this.keepDays = 7,
    this.every = const Duration(minutes: 30),
    this.iterations = backupIterations,
    this.developerKey = developerBackupKey,
  }) : now = now ?? DateTime.now;

  final BackupVault vault;
  final String shopId;

  /// The shop's data as it is now; null when it is not fully loaded.
  final Map<String, Object?>? Function() snapshot;
  final DateTime Function() now;
  final int keepDays;

  /// Today's copy is rewritten at most this often.
  final Duration every;
  final int iterations;
  final String developerKey;

  Future<void>? _running;

  Future<Map<String, Object?>> _cfg() async {
    final raw = await vault.read(_config);
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  Future<List<BackupCopy>> copies() async {
    final out = <BackupCopy>[];
    for (final n in await vault.names()) {
      if (!n.startsWith(_prefix)) continue;
      final ms = int.tryParse(n.substring(_prefix.length).split('.').first);
      if (ms != null) out.add(BackupCopy(n, DateTime.fromMillisecondsSinceEpoch(ms)));
    }
    return out..sort((a, b) => b.at.compareTo(a.at));
  }

  Future<BackupStatus> status() async {
    final c = await _cfg();
    final e = c['exported_at'] as String?;
    return BackupStatus(enabled: c['public'] != null, copies: await copies(), lastExport: e == null ? null : DateTime.tryParse(e));
  }

  /// Turns the copy on (or changes the password) and writes one right away.
  /// Older copies still open with the password they were written with.
  Future<bool> enable(String password) async {
    final salt = randomBytes(16);
    final c = await _cfg();
    c['salt'] = base64Encode(salt);
    c['public'] = await passwordPublicKey(password, salt, iterations: iterations);
    await vault.write(_config, jsonEncode(c));
    return run(force: true);
  }

  /// Writes today's copy when due. True when a copy was written. Never throws.
  Future<bool> run({bool force = false}) async {
    while (_running != null) {
      await _running;
    }
    var wrote = false;
    try {
      await (_running = () async {
        wrote = await _write(force);
      }());
    } catch (_) {
      wrote = false;
    } finally {
      _running = null;
    }
    return wrote;
  }

  Future<bool> _write(bool force) async {
    final c = await _cfg();
    final public = c['public'] as String?;
    if (public == null) return false;
    final t = now();
    final old = await copies();
    if (!force && old.isNotEmpty) {
      final last = old.first.at;
      if (_sameDay(last, t) && t.difference(last) < every) return false;
    }
    final data = snapshot();
    if (data == null) return false;
    final file = await sealBackup(data: data, shop: shopId, at: t, salt: base64Decode(c['salt'] as String), recipients: {'owner': public, 'developer': developerKey}, iterations: iterations);
    final name = '$_prefix${t.millisecondsSinceEpoch}.gsbackup';
    await vault.write(name, file);
    if (await vault.read(name) != file) {
      await vault.delete(name);
      return false;
    }
    final days = <String>{_day(t)};
    for (final o in old) {
      if (o.name == name) continue;
      // one per day, newest days first
      if (days.contains(_day(o.at)) || days.length >= keepDays) {
        await vault.delete(o.name);
      } else {
        days.add(_day(o.at));
      }
    }
    return true;
  }

  Future<String?> read(String name) => vault.read(name);

  Future<void> markExported() async {
    final c = await _cfg();
    c['exported_at'] = now().toIso8601String();
    await vault.write(_config, jsonEncode(c));
  }

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';
  static bool _sameDay(DateTime a, DateTime b) => _day(a) == _day(b);
}
