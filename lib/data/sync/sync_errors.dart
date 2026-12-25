/// What the sync does with an error of one queued write.
library;

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

enum SyncFail {
  /// No connection, server busy, session or app build refused: keep the order
  /// and try again later.
  wait,

  /// The server will never take this write: park it, the rest goes on.
  refused,

  /// Refused because the sale was changed on another device after this copy.
  conflict,

  /// An answer nobody planned for: a few tries, then parked like [refused].
  unknown,
}

/// Tries of an [SyncFail.unknown] write before it is parked.
const syncUnknownTries = 3;

SyncFail syncFailOf(Object e) {
  if (e is! sb.PostgrestException) return SyncFail.wait;
  final c = e.code ?? '';
  if (c == 'GS411') return SyncFail.conflict;
  // PGRST204: a column this build sends that the server lacks (its SQL is
  // not applied yet).
  if (const {'42501', '23514', '23505', 'PGRST204'}.contains(c)) return SyncFail.refused;
  final wait = c.isEmpty ||
      c.startsWith('GS') || // GS426: newer build wanted
      c.startsWith('PGRST0') || // no database connection
      c.startsWith('PGRST3') || // sign-in expired
      RegExp(r'^(08|53|55|57|58)...$').hasMatch(c) || // connection, resources, locks, shutdown
      c == '40001' || c == '40P01' || // two writes at once
      RegExp(r'^(401|403|407|408|429|5\d\d)$').hasMatch(c); // gateway
  return wait ? SyncFail.wait : SyncFail.unknown;
}
