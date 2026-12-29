/// «دخول الدعم بموافقة المحل» (v199): the developer account comes into a
/// customer's shop only after the owner (or a manager) says yes; while he
/// works, the shop's app pauses. The server enforces it (is_developer /
/// is_member are false for him until the yes); this is what the app shows.
library;

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Where the developer's last request at this shop stands.
enum SupportStatus {
  none,
  pending,
  approved,
  rejected,
  ended,
  expired;

  static SupportStatus fromKey(String? k) => SupportStatus.values.firstWhere((s) => s.name == k, orElse: () => SupportStatus.none);
}

/// A request the owner / manager is asked to answer.
class SupportAsk {
  const SupportAsk({required this.id, this.requestedAt, this.expiresAt});
  final String id;
  final DateTime? requestedAt;
  final DateTime? expiresAt;
}

/// `support_state()`.
class SupportConsentState {
  const SupportConsentState({
    this.on = false,
    this.developer = false,
    this.id,
    this.status = SupportStatus.none,
    this.expiresAt,
    this.endReason,
    this.ask,
    this.paused = false,
  });

  /// The server has no v199, or the shop switched it off: as before.
  static const off = SupportConsentState();

  factory SupportConsentState.fromJson(Map<String, Object?> j) {
    DateTime? at(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
    final a = (j['ask'] as Map?)?.cast<String, Object?>();
    return SupportConsentState(
      on: j['on'] == true,
      developer: j['developer'] == true,
      id: j['id'] as String?,
      status: SupportStatus.fromKey(j['status'] as String?),
      expiresAt: at(j['expires_at']),
      endReason: j['end_reason'] as String?,
      ask: a == null || a['id'] == null ? null : SupportAsk(id: a['id'] as String, requestedAt: at(a['requested_at']), expiresAt: at(a['expires_at'])),
      paused: j['paused'] == true,
    );
  }

  /// The shop wants its yes before the developer comes in.
  final bool on;

  /// The account asking is the developer's.
  final bool developer;
  final String? id;
  final SupportStatus status;
  final DateTime? expiresAt;

  /// `signed_out`, `closed`, `idle`, `cancelled`, `unanswered`.
  final String? endReason;

  /// Owner / manager: a request waiting for «موافق» / «رفض».
  final SupportAsk? ask;

  /// The shop's people: the developer is working now.
  final bool paused;

  /// The developer's app shows only the waiting / answer screen.
  bool get developerLocked => on && developer && status != SupportStatus.approved;
}

abstract interface class SupportConsentService {
  Future<SupportConsentState> state();

  /// The developer: asks the shop (one waiting request at a time).
  Future<SupportConsentState> request();

  /// Owner / manager: «موافق» ([ok] true) or «رفض».
  Future<SupportConsentState> answer(String id, {required bool ok});

  /// The developer's app, each minute: [active] = he used it since.
  Future<SupportConsentState> beat({required bool active});

  /// Sign-out: ends his request or visit.
  Future<void> end();
}

/// v199 RPCs. A server without them answers [SupportConsentState.off].
class SupabaseSupportConsent implements SupportConsentService {
  SupabaseSupportConsent(this.client);
  final sb.SupabaseClient client;

  Future<SupportConsentState> _call(String fn, [Map<String, Object?>? params]) async {
    try {
      final r = await client.rpc(fn, params: params);
      return r is Map ? SupportConsentState.fromJson(r.cast()) : SupportConsentState.off;
    } on sb.PostgrestException catch (e) {
      if (e.code == 'PGRST202') return SupportConsentState.off; // no v199 on this server
      rethrow;
    }
  }

  @override
  Future<SupportConsentState> state() => _call('support_state');

  @override
  Future<SupportConsentState> request() => _call('support_request');

  @override
  Future<SupportConsentState> answer(String id, {required bool ok}) => _call('support_answer', {'p_id': id, 'p_ok': ok});

  @override
  Future<SupportConsentState> beat({required bool active}) => _call('support_beat', {'p_active': active});

  @override
  Future<void> end() async {
    try {
      await client.rpc('support_end');
    } catch (_) {}
  }
}

/// In memory, for tests and previews: one shop, one developer.
class FakeSupportConsent implements SupportConsentService {
  FakeSupportConsent({this.developer = false, SupportConsentState? initial}) : current = initial ?? const SupportConsentState(on: true);

  final bool developer;
  SupportConsentState current;
  final calls = <String>[];

  SupportConsentState _set(SupportConsentState s) => current = s;

  @override
  Future<SupportConsentState> state() async {
    calls.add('state');
    return current;
  }

  @override
  Future<SupportConsentState> request() async {
    calls.add('request');
    if (!current.on || current.status == SupportStatus.pending || current.status == SupportStatus.approved) return current;
    return _set(SupportConsentState(on: true, developer: true, id: 'req', status: SupportStatus.pending));
  }

  @override
  Future<SupportConsentState> answer(String id, {required bool ok}) async {
    calls.add('answer:$ok');
    return _set(SupportConsentState(on: true, paused: ok));
  }

  @override
  Future<SupportConsentState> beat({required bool active}) async {
    calls.add('beat:$active');
    return current;
  }

  @override
  Future<void> end() async {
    calls.add('end');
    _set(SupportConsentState(on: current.on, developer: developer, status: SupportStatus.ended, endReason: 'signed_out'));
  }
}
