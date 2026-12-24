import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../contracts.dart';
import '../sync/feature_store.dart';
import '../sync/sync_queue.dart';
import '../watch.dart';

/// License of the member's shop, persisted under `license` so the app keeps
/// working offline for [licenseOfflineGrace]. Filled by the auth check
/// (`access_status`), re-checked on resume through [recheck].
class SupabaseLicenseService implements LicenseService {
  SupabaseLicenseService({required this.store, required this.clock, required this.recheck, this.onChange});
  final KeyValueStore store;
  final AppClock clock;
  final Future<void> Function() recheck;

  /// Mirrors the state into the local cache.
  final void Function(LicenseState s)? onChange;
  final _hub = ChangeHub();
  LicenseState _s = const LicenseState();

  @override
  LicenseState get current => _s;
  @override
  Stream<LicenseState> watch() => _hub.watch(() => _s);

  void _set(LicenseState s) {
    _s = s;
    onChange?.call(s);
    _hub.notify();
  }

  /// Loads the cache; the very first start counts as an unverified check so
  /// the grace runs from there.
  Future<void> load() async {
    final raw = await store.read('license');
    if (raw != null) {
      try {
        _s = LicenseState.fromJson((jsonDecode(raw) as Map).cast());
        onChange?.call(_s);
        return;
      } catch (_) {}
    }
    _s = LicenseState(checkedAt: clock.now());
    onChange?.call(_s);
    await store.write('license', jsonEncode(_s.toJson()));
  }

  /// A successful server answer.
  Future<void> remember(LicenseInfo? info) async {
    _set(LicenseState(info: info ?? LicenseInfo.permanent, checkedAt: clock.now()));
    await store.write('license', jsonEncode(_s.toJson()));
  }

  @override
  Future<void> refresh() async {
    _set(_s.copyWith(checking: true));
    try {
      await recheck();
    } catch (_) {
    } finally {
      _set(_s.copyWith(checking: false));
    }
  }
}

/// Developer RPCs (`admin_*`) and the `auth_events` table.
class SupabaseAdminRepository implements AdminRepository {
  SupabaseAdminRepository(this.db);
  final sb.SupabaseClient db;

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on sb.PostgrestException catch (e) {
      if (isStaffLimitMessage(e.message)) throw staffLimitError(null);
      throw switch (e.code) {
        '42501' => e.message.contains('reserved') ? const DataException('reserved', 'هذا البريد خاص بالمطوّر') : DataException.permission,
        '23505' => const DataException('conflict', 'هذا البريد مضاف من قبل'),
        '22023' when e.message.contains('weak_password') => weakPasswordError,
        'P0002' => DataException.notFound,
        _ => DataException('server', e.message),
      };
    } on DataException {
      rethrow;
    } catch (_) {
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  List<Map<String, Object?>> _list(Object? r) => [for (final x in (r as List? ?? const [])) (x as Map).cast<String, Object?>()];

  @override
  Future<List<ShopLicense>> shops() => _call(() async => _list(await db.rpc('admin_shops')).map(ShopLicense.fromJson).toList());

  @override
  Future<ShopLicense> setLicense(String shopId, LicenseInfo l) => _call(() async {
    final r = await db.rpc('admin_set_license', params: {
      'p_shop': shopId,
      'p_type': l.type.key,
      'p_until': l.type == LicenseType.until ? l.until : null,
      'p_active': l.active,
      'p_note': l.note,
    });
    return ShopLicense.fromJson((r as Map).cast());
  });

  @override
  Future<ShopLicense> setPaused(String shopId, {required bool paused}) => _call(() async {
    final r = await db.rpc('admin_set_pause', params: {'p_shop': shopId, 'p_paused': paused});
    return ShopLicense.fromJson((r as Map).cast());
  });

  @override
  Future<ShopLicense> setOwnerMessage(String shopId, String message) => _call(() async {
    final r = await db.rpc('admin_set_owner_message', params: {'p_shop': shopId, 'p_message': message.trim()});
    return ShopLicense.fromJson((r as Map).cast());
  });

  @override
  Future<int> pushNotify(String shopId, {required String title, required String text}) => _call(() async {
    final r = await db.rpc('admin_push_notify', params: {'p_shop': shopId, 'p_title': title.trim(), 'p_text': text.trim()});
    return ((r as Map)['devices'] as num?)?.toInt() ?? 0;
  });

  @override
  Future<ShopLicense> setLockGrace(String shopId, DateTime? until) => _call(() async {
    final r = await db.rpc('admin_set_lock_grace', params: {'p_shop': shopId, 'p_until': until?.toUtc().toIso8601String()});
    return ShopLicense.fromJson((r as Map).cast());
  });

  @override
  Future<ShopLicense> setTheme(String shopId, String? themeId) => _call(() async {
    final r = await db.rpc('admin_set_theme', params: {'p_shop': shopId, 'p_theme': themeId});
    return ShopLicense.fromJson((r as Map).cast());
  });

  @override
  Future<List<PendingUser>> pendingUsers() =>
      _call(() async => _list(await db.rpc('admin_pending_users')).map(PendingUser.fromJson).toList());

  @override
  Future<void> approveUser({required String userId, required String shopId, required Role role}) =>
      _call(() => db.rpc('admin_approve_user', params: {'p_user': userId, 'p_shop': shopId, 'p_role': role.key}));

  @override
  Future<void> rejectUser(String userId) => _call(() => db.rpc('admin_reject_user', params: {'p_user': userId}));

  @override
  Future<List<UnconfirmedUser>> unconfirmedUsers() =>
      _call(() async => _list(await db.rpc('admin_unconfirmed_users')).map(UnconfirmedUser.fromJson).toList());

  @override
  Future<void> confirmEmail(String email) => _call(() => db.rpc('admin_confirm_email', params: {'p_email': email}));

  @override
  Future<void> setPassword({required String userId, required String password, bool confirmEmail = false}) => _call(
    () => db.rpc('admin_set_password', params: {'p_user': userId, 'p_password': password, 'p_confirm': confirmEmail}),
  );

  @override
  Future<List<AdminMember>> members(String shopId) =>
      _call(() async => _list(await db.rpc('admin_members', params: {'p_shop': shopId})).map(AdminMember.fromJson).toList());

  @override
  Future<void> setBlocked(String memberId, {required bool blocked, String reason = ''}) =>
      _call(() => db.rpc('admin_set_block', params: {'p_member': memberId, 'p_blocked': blocked, 'p_reason': reason}));

  @override
  Future<void> saveMember({required String shopId, String? memberId, required String email, required Role role, bool active = true}) =>
      _call(() => db.rpc('admin_save_member', params: {'p_shop': shopId, 'p_member': memberId, 'p_email': email, 'p_role': role.key, 'p_active': active}));

  @override
  Future<void> removeMember(String memberId) => _call(() => db.rpc('admin_remove_member', params: {'p_member': memberId}));

  @override
  Future<List<PresenceEntry>> presence() =>
      _call(() async => _list(await db.rpc('admin_presence')).map(PresenceEntry.fromJson).toList());

  @override
  Future<List<AuthEvent>> authEvents([AuthEventFilter filter = const AuthEventFilter()]) => _call(() async {
    var q = db.from('auth_events').select();
    if (filter.deniedOnly) q = q.neq('outcome', 'success');
    if (filter.successOnly) q = q.eq('outcome', 'success');
    final e = filter.email.trim().replaceAll(RegExp(r'[%,()*]'), '');
    if (e.isNotEmpty) q = q.ilike('email', '%$e%');
    if (filter.sinceDays != null) {
      q = q.gte('at', DateTime.now().toUtc().subtract(Duration(days: filter.sinceDays!)).toIso8601String());
    }
    final rows = await q.order('at', ascending: false).limit(filter.limit);
    return [for (final r in rows) AuthEvent.fromRow(r.cast())];
  });
}
