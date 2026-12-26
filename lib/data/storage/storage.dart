/// Server space of the shop (REFERENCE §21): how full the database is, the
/// rolling cleanup of SECONDARY records, and the full reset.
///
/// Server: `storage_status` / `storage_prune` / `storage_reset`
/// (migration v141). Owner or developer only.
library;

import 'package:flutter/foundation.dart';
import 'package:gold_core/gold_core.dart' show tx, tr;

/// Alert levels (percent of the plan's limit).
const storageWarnPct = 80.0;
const storageCritPct = 90.0;

/// Fewest days the rolling cleanup may keep (server enforces the same).
const storageMinKeepDays = 30;

/// Confirmation word the server wants for a full reset.
const storageResetWord = 'RESET';

enum StorageLevel { ok, warn, critical }

@immutable
class StorageStatus {
  const StorageStatus({
    required this.usedBytes,
    required this.limitBytes,
    required this.pct,
    this.dbBytes = 0,
    this.logsBytes = 0,
    this.dataBytes = 0,
    this.oldestLogAt,
    this.warnPct = storageWarnPct,
    this.critPct = storageCritPct,
  });

  factory StorageStatus.fromJson(Map<String, Object?> j) {
    int i(String k) => (j[k] as num?)?.toInt() ?? 0;
    double d(String k, double or) => (j[k] as num?)?.toDouble() ?? or;
    final o = j['oldest_log_at'] as String?;
    return StorageStatus(
      usedBytes: i('used_bytes'),
      limitBytes: i('limit_bytes'),
      pct: d('pct', 0),
      dbBytes: i('db_bytes'),
      logsBytes: i('logs_bytes'),
      dataBytes: i('data_bytes'),
      oldestLogAt: o == null ? null : DateTime.tryParse(o)?.toLocal(),
      warnPct: d('warn_pct', storageWarnPct),
      critPct: d('crit_pct', storageCritPct),
    );
  }

  /// Estimated use as the Supabase dashboard counts it.
  final int usedBytes;
  final int limitBytes;
  final double pct;

  /// `pg_database_size` (what the server measures itself).
  final int dbBytes;

  /// Secondary records (prices, logs, sessions): what the cleanup can free.
  final int logsBytes;

  /// The shop's own records (sales, customers, debts...).
  final int dataBytes;
  final DateTime? oldestLogAt;
  final double warnPct;
  final double critPct;

  StorageLevel get level => pct >= critPct
      ? StorageLevel.critical
      : pct >= warnPct
          ? StorageLevel.warn
          : StorageLevel.ok;
}

/// `12.4 ميغا` / `850 كيلو`.
String storageSize(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return tx('${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} غيغا', tr('{0} جيجابايت', [(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)]));
  if (bytes >= 1024 * 1024) return tx('${(bytes / (1024 * 1024)).toStringAsFixed(1)} ميغا', tr('{0} ميجابايت', [(bytes / (1024 * 1024)).toStringAsFixed(1)]));
  return tx('${(bytes / 1024).ceil()} كيلو', tr('{0} كيلوبايت', [(bytes / 1024).ceil()]));
}

/// Shop's server space. Online only; throws [DataException] on failure.
abstract interface class StorageService {
  Future<StorageStatus> status();

  /// Deletes secondary records older than [keepDays] (≥ [storageMinKeepDays]).
  /// Returns the number of rows removed.
  Future<int> prune({required int keepDays});

  /// Deletes every record of the shop (shop, staff and settings stay).
  /// Returns the number of rows removed.
  Future<int> reset();
}
