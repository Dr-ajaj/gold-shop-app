import 'package:gold_core/gold_core.dart' show tr;
import 'dart:math';

import 'common.dart';
import 'records.dart';

// Developer control (لوحة المطوّر) and per-shop licensing.

enum LicenseType {
  permanent('permanent', 'دائم'),
  until('until', 'لحد تاريخ');

  const LicenseType(this.key, this.labelAr);
  final String key;
  final String labelAr;
  static LicenseType fromKey(String? k) => k == 'until' ? LicenseType.until : LicenseType.permanent;
}

/// License of one shop (columns `shops.license_*`).
class LicenseInfo {
  const LicenseInfo({
    this.type = LicenseType.permanent,
    this.until,
    this.active = true,
    this.note = '',
    this.membersUsed,
    this.paused = false,
    this.ownerMessage = '',
    this.ownerMessageUntil,
    this.shopName = '',
    this.plan = '',
  });

  /// What a shop gets when nothing is known yet.
  static const permanent = LicenseInfo();

  final LicenseType type;

  /// Last valid day `yyyy-MM-dd` (inclusive) when [type] is [LicenseType.until].
  final String? until;
  final bool active;

  /// Developer's internal note (ملاحظة داخلية); the server sends it to the developer only.
  final String note;

  /// Temporarily paused by the developer (reversible with «استئناف»).
  final bool paused;

  /// Message from the developer shown to the owner as a dismissible banner.
  final String ownerMessage;

  /// The message is gone from then on (v204); null = it stays.
  final DateTime? ownerMessageUntil;

  /// The shop's name on its server (the developer renames it from the hub).
  final String shopName;

  /// The shop's plan on its server (`shops.plan`: `trial`, `basic`, `full`, …;
  /// '' when unknown or from a server older than v194).
  final String plan;

  /// The copy's kind for «حول التطبيق»: a trial, paid by the month (a
  /// license until a date), or paid for good (a permanent license).
  String get copyKindAr => plan == 'trial' ? tr('تجريبية') : (type == LicenseType.until ? tr('مدفوعة شهرية') : tr('مدفوعة دائمة'));

  /// Days left of a trial copy after [today] (`yyyy-MM-dd`): 0 on its last
  /// day, null when the copy is not a trial with an end date.
  int? trialDaysLeft(String today) {
    if (plan != 'trial' || type != LicenseType.until || until == null) return null;
    final end = DateTime.tryParse(until!), now = DateTime.tryParse(today);
    if (end == null || now == null) return null;
    final d = DateTime.utc(end.year, end.month, end.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    return d < 0 ? 0 : d;
  }

  /// Active (not blocked) members right now (server answer; null when unknown).
  final int? membersUsed;

  LicenseInfo copyWith({LicenseType? type, String? Function()? until, bool? active, String? note, bool? paused, String? ownerMessage}) => LicenseInfo(
    type: type ?? this.type,
    until: until != null ? until() : this.until,
    active: active ?? this.active,
    note: note ?? this.note,
    membersUsed: membersUsed,
    paused: paused ?? this.paused,
    ownerMessage: ownerMessage ?? this.ownerMessage,
    ownerMessageUntil: ownerMessage == null ? ownerMessageUntil : null,
    plan: plan,
  );

  factory LicenseInfo.fromJson(Map<String, Object?> j) => LicenseInfo(
    type: LicenseType.fromKey(j['type'] as String?),
    until: (j['until'] as String?)?.substring(0, 10),
    active: (j['active'] as bool?) ?? true,
    note: (j['note'] as String?) ?? '',
    membersUsed: (j['members_used'] as num?)?.toInt(),
    paused: (j['paused'] as bool?) ?? false,
    ownerMessage: (j['owner_message'] as String?) ?? '',
    ownerMessageUntil: DateTime.tryParse('${j['owner_message_until']}'),
    shopName: ((j['name_ar'] as String?) ?? '').trim(),
    plan: ((j['plan'] as String?) ?? '').trim(),
  );
  Map<String, Object?> toJson() => {
    'type': type.key,
    'until': until,
    'active': active,
    'note': note,
    'members_used': membersUsed,
    'paused': paused,
    'owner_message': ownerMessage,
    if (ownerMessageUntil != null) 'owner_message_until': ownerMessageUntil!.toUtc().toIso8601String(),
    'name_ar': shopName,
    'plan': plan,
  };

  @override
  bool operator ==(Object other) =>
      other is LicenseInfo &&
      other.type == type &&
      other.until == until &&
      other.active == active &&
      other.note == note &&
      other.paused == paused &&
      other.ownerMessage == ownerMessage &&
      other.ownerMessageUntil == ownerMessageUntil &&
      other.shopName == shopName &&
      other.plan == plan;
  @override
  int get hashCode => Object.hash(type, until, active, note, paused, ownerMessage, ownerMessageUntil, shopName, plan);
}

enum LicenseVerdict {
  ok,

  /// Fewer than [licenseWarnDays] days left: banner for the owner.
  expiringSoon,

  /// `license_active = false`.
  suspended,

  /// `license_paused = true`: polite «موقوف مؤقتاً» screen, reversible.
  paused,

  /// Past `license_until`.
  expired,

  /// No successful check for more than [licenseOfflineGrace].
  needsCheck;

  bool get locked => this == suspended || this == paused || this == expired || this == needsCheck;
}

/// How long the cached license is trusted without reaching the server.
/// 10 days (decision 2026-12-09, REFERENCE §19; was 3).
const licenseOfflineGrace = Duration(days: 10);

/// Owner banner shows from this many days before the last day.
const licenseWarnDays = 7;

class LicenseCheck {
  const LicenseCheck(this.verdict, {this.daysLeft});
  final LicenseVerdict verdict;

  /// Days until the last valid day (0 = today is the last day); null for permanent.
  final int? daysLeft;
  bool get locked => verdict.locked;
}

/// Decides what the app shows for a cached license.
///
/// [checkedAt] is the last successful server check (or, before the first one,
/// when this device first started without one). Suspension and expiry win over
/// the offline grace, so a known-bad license stays locked offline too.
///
/// [graceUntil] (developer «مهلة») extends the offline grace up to that time.
LicenseCheck evaluateLicense(LicenseInfo? info, {required DateTime? checkedAt, required DateTime now, DateTime? graceUntil}) {
  final l = info ?? LicenseInfo.permanent;
  if (!l.active) return const LicenseCheck(LicenseVerdict.suspended);
  if (l.paused) return const LicenseCheck(LicenseVerdict.paused);
  int? left;
  if (l.type == LicenseType.until) {
    final u = l.until;
    if (u == null) return const LicenseCheck(LicenseVerdict.expired);
    final p = u.split('-').map(int.parse).toList();
    final today = DateTime.utc(now.year, now.month, now.day);
    left = DateTime.utc(p[0], p[1], p[2]).difference(today).inDays;
    if (left < 0) return LicenseCheck(LicenseVerdict.expired, daysLeft: left);
  }
  final inGrace = graceUntil != null && now.isBefore(graceUntil);
  if (!inGrace && (checkedAt == null || now.difference(checkedAt) > licenseOfflineGrace)) {
    return LicenseCheck(LicenseVerdict.needsCheck, daysLeft: left);
  }
  if (left != null && left < licenseWarnDays) return LicenseCheck(LicenseVerdict.expiringSoon, daysLeft: left);
  return LicenseCheck(LicenseVerdict.ok, daysLeft: left);
}

/// Cached license of the signed-in member's shop.
class LicenseState {
  const LicenseState({this.info, this.checkedAt, this.checking = false});
  final LicenseInfo? info;

  /// Last successful server check (or first unverified start).
  final DateTime? checkedAt;
  final bool checking;

  LicenseCheck check(DateTime now, {DateTime? graceUntil}) => evaluateLicense(info, checkedAt: checkedAt, now: now, graceUntil: graceUntil);

  LicenseState copyWith({LicenseInfo? info, DateTime? checkedAt, bool? checking}) =>
      LicenseState(info: info ?? this.info, checkedAt: checkedAt ?? this.checkedAt, checking: checking ?? this.checking);

  factory LicenseState.fromJson(Map<String, Object?> j) => LicenseState(
    info: j['info'] is Map ? LicenseInfo.fromJson((j['info'] as Map).cast()) : null,
    checkedAt: dtOrNull(j['checked_at']),
  );
  Map<String, Object?> toJson() => {'info': info?.toJson(), 'checked_at': checkedAt?.toUtc().toIso8601String()};
}

/// A shop as the developer sees it.
class ShopLicense {
  const ShopLicense({required this.shopId, required this.nameAr, required this.customerNo, required this.license, this.lockGraceUntil, this.activeTheme});
  final String shopId;
  final String nameAr;
  final int customerNo;
  final LicenseInfo license;

  /// Developer-only «مهلة»: until then the shop's apps may keep writing while
  /// offline longer than 3 days or on an older build (null = none).
  final DateTime? lockGraceUntil;

  /// Developer-only: seasonal theme switched on for the shop ('winter'), null = none.
  final String? activeTheme;

  factory ShopLicense.fromJson(Map<String, Object?> j) => ShopLicense(
    shopId: j['shop_id'] as String,
    nameAr: (j['name_ar'] as String?) ?? '',
    customerNo: (j['customer_no'] as num?)?.toInt() ?? 0,
    license: LicenseInfo.fromJson(j),
    lockGraceUntil: dtOrNull(j['lock_grace_until']),
    activeTheme: themeIdOrNull(j['active_theme']),
  );
}

/// A member row for the developer panel (`admin_members`).
class AdminMember {
  const AdminMember({
    required this.member,
    this.addedByEmail,
    this.lastLoginAt,
  });
  final Member member;
  final String? addedByEmail;
  final DateTime? lastLoginAt;

  String get id => member.id;
  bool get blocked => member.blockedByDeveloper;

  factory AdminMember.fromJson(Map<String, Object?> j) => AdminMember(
    member: Member.fromRow(j),
    addedByEmail: j['added_by_email'] as String?,
    lastLoginAt: dtOrNull(j['last_login_at']),
  );
}

enum AuthOutcome {
  success('success', 'دخول ناجح'),
  notMember('denied_not_member', 'مرفوض — ليس موظفاً'),
  blocked('denied_blocked', 'مرفوض — موقوف'),
  license('denied_license', 'مرفوض — الترخيص');

  const AuthOutcome(this.key, this._labelAr);
  final String key;
  final String _labelAr;
  String get labelAr => tr(_labelAr);
  bool get denied => this != success;
  static AuthOutcome fromKey(String? k) => AuthOutcome.values.firstWhere((o) => o.key == k, orElse: () => AuthOutcome.notMember);
}

/// One sign-in attempt (table `auth_events`).
class AuthEvent {
  const AuthEvent({
    required this.id,
    required this.at,
    required this.email,
    required this.provider,
    required this.outcome,
    this.platform = '',
    this.device = '',
    this.appVersion = '',
    this.developer = false,
    this.detail = '',
  });
  final String id;
  final DateTime at;
  final String email;

  /// `google` | `email` | `other`.
  final String provider;
  final AuthOutcome outcome;
  final String platform;
  final String device;
  final String appVersion;
  final bool developer;

  /// e.g. `access_expired`.
  final String detail;

  String get outcomeAr => switch (detail) {
    'access_expired' => tr('مرفوض — انتهت الصلاحية'),
    'device_pending' || 'device_unregistered' => tr('مرفوض — الجهاز بانتظار الموافقة'),
    'device_blocked' => tr('مرفوض — الجهاز محظور'),
    'owner_locked' => tr('مرفوض — قفله صاحب المحل'),
    _ => outcome.labelAr,
  };

  String get providerAr => switch (provider) {
    'google' => 'Google',
    'email' => tr('إيميل'),
    _ => tr('غير ذلك'),
  };

  factory AuthEvent.fromRow(Map<String, Object?> r) => AuthEvent(
    id: r['id'] as String,
    at: DateTime.parse(r['at'] as String),
    email: (r['email'] as String?) ?? '',
    provider: (r['provider'] as String?) ?? 'other',
    outcome: AuthOutcome.fromKey(r['outcome'] as String?),
    platform: (r['platform'] as String?) ?? '',
    device: (r['device'] as String?) ?? '',
    appVersion: (r['app_version'] as String?) ?? '',
    developer: (r['developer'] as bool?) ?? false,
    detail: (r['detail'] as String?) ?? '',
  );
}

/// Filters of the sign-in log.
class AuthEventFilter {
  const AuthEventFilter({this.email = '', this.deniedOnly = false, this.successOnly = false, this.sinceDays, this.limit = 200});
  final String email;
  final bool deniedOnly;
  final bool successOnly;

  /// Only the last N days; null = all.
  final int? sinceDays;
  final int limit;

  bool matches(AuthEvent e, DateTime now) {
    if (deniedOnly && !e.outcome.denied) return false;
    if (successOnly && e.outcome.denied) return false;
    if (email.trim().isNotEmpty && !e.email.toLowerCase().contains(email.trim().toLowerCase())) return false;
    if (sinceDays != null && e.at.isBefore(now.subtract(Duration(days: sinceDays!)))) return false;
    return true;
  }

  AuthEventFilter copyWith({String? email, bool? deniedOnly, bool? successOnly, int? Function()? sinceDays}) => AuthEventFilter(
    email: email ?? this.email,
    deniedOnly: deniedOnly ?? this.deniedOnly,
    successOnly: successOnly ?? this.successOnly,
    sinceDays: sinceDays != null ? sinceDays() : this.sinceDays,
    limit: limit,
  );

  @override
  bool operator ==(Object other) =>
      other is AuthEventFilter && other.email == email && other.deniedOnly == deniedOnly && other.successOnly == successOnly && other.sinceDays == sinceDays && other.limit == limit;
  @override
  int get hashCode => Object.hash(email, deniedOnly, successOnly, sinceDays, limit);
}

/// A signed-up account with no shop membership yet («بانتظار الموافقة»).
class PendingUser {
  const PendingUser({required this.id, required this.email, required this.createdAt, this.confirmed = false});
  final String id;
  final String email;
  final DateTime createdAt;

  /// E-mail confirmed (the server lists confirmed accounts only).
  final bool confirmed;

  factory PendingUser.fromJson(Map<String, Object?> j) => PendingUser(
    id: j['id'] as String,
    email: (j['email'] as String?) ?? '',
    createdAt: dtOrNull(j['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    confirmed: j['confirmed'] == true,
  );
}

/// Roles a shop owner may grant (owner comes from the developer only).
const ownerGrantableRoles = [Role.manager, Role.sales, Role.viewer];

/// A sign-up whose e-mail is not confirmed yet (`admin_unconfirmed_users`).
class UnconfirmedUser {
  const UnconfirmedUser({required this.id, required this.email, required this.createdAt, this.memberShopId});
  final String id;
  final String email;
  final DateTime? createdAt;

  /// Shop where this e-mail is already invited (null = not invited anywhere).
  final String? memberShopId;
  bool get invited => memberShopId != null;

  factory UnconfirmedUser.fromJson(Map<String, Object?> j) => UnconfirmedUser(
    id: j['id'] as String,
    email: (j['email'] as String?) ?? '',
    createdAt: dtOrNull(j['created_at']),
    memberShopId: j['member_shop_id'] as String?,
  );
}

/// Owner side (`owner_unconfirmed_accounts`): an account that signed up but
/// never confirmed its e-mail, which the owner may confirm and take in.
class UnconfirmedStaff {
  const UnconfirmedStaff({required this.userId, required this.email, this.createdAt, this.memberId, this.memberRole});
  final String userId;
  final String email;
  final DateTime? createdAt;

  /// This shop's row for the e-mail when the owner already added it.
  final String? memberId;
  final Role? memberRole;
  bool get added => memberId != null;

  factory UnconfirmedStaff.fromJson(Map<String, Object?> j) => UnconfirmedStaff(
    userId: j['user_id'] as String,
    email: (j['email'] as String?) ?? '',
    createdAt: dtOrNull(j['created_at']),
    memberId: j['member_id'] as String?,
    memberRole: j['member_role'] == null ? null : Role.fromKey(j['member_role'] as String),
  );
}

/// Result of the `access_status` RPC.
class AccessStatus {
  const AccessStatus({this.developer = false, this.member, this.shopId, this.license, this.today, this.joinShop, this.joinRejected = false, this.rejected = false, this.lockGraceUntil, this.activeTheme, this.supportNumbersVisible = false, this.deviceState = 'ok'});
  final bool developer;
  final Member? member;

  /// v157: `ok`, or why this device or account is shut (see [AuthState.deviceState]).
  final String deviceState;
  final String? shopId;
  final LicenseInfo? license;

  /// Server's Damascus date `yyyy-MM-dd`.
  final String? today;

  /// Non-member who used an owner's invite code: name of that shop.
  final String? joinShop;

  /// That shop's owner rejected the request.
  final bool joinRejected;

  /// Non-member whose sign-up the developer rejected (no open invite request).
  final bool rejected;

  /// Developer grace of the member's shop: the local write lock is relaxed
  /// until then (`shops.lock_grace_until`; never shown in the UI).
  final DateTime? lockGraceUntil;

  /// Seasonal theme the developer switched on for the member's shop
  /// (`shops.active_theme`, e.g. 'winter'); null = none.
  final String? activeTheme;

  /// «الدعم الفني»: the shop owner lets tech support (the developer account)
  /// see the numbers (`shops.support_numbers_visible`); false = hidden.
  final bool supportNumbersVisible;

  bool get blocked => member?.blockedByDeveloper ?? false;

  factory AccessStatus.fromJson(Map<String, Object?> j) {
    final m = j['member'] is Map ? (j['member'] as Map).cast<String, Object?>() : null;
    final l = j['license'] is Map ? (j['license'] as Map).cast<String, Object?>() : null;
    final jr = j['join_request'] is Map ? (j['join_request'] as Map).cast<String, Object?>() : null;
    return AccessStatus(
      developer: (j['developer'] as bool?) ?? false,
      member: m == null ? null : Member.fromRow(m),
      shopId: m?['shop_id'] as String?,
      license: l == null ? null : LicenseInfo.fromJson(l),
      today: (j['today'] as String?)?.substring(0, 10),
      joinShop: jr == null ? null : ((jr['shop_name'] as String?) ?? ''),
      joinRejected: jr?['rejected'] == true,
      rejected: j['rejected'] == true,
      lockGraceUntil: dtOrNull(j['lock_grace_until']),
      activeTheme: themeIdOrNull(j['active_theme']),
      supportNumbersVisible: j['support_numbers_visible'] == true,
      deviceState: (j['device_state'] as String?) ?? 'ok',
    );
  }
}

/// Theme id from the server: trimmed, empty → null.
String? themeIdOrNull(Object? v) {
  final s = v is String ? v.trim() : '';
  return s.isEmpty ? null : s;
}

/// Someone waiting for the owner's approval (`owner_join_requests`): used
/// the owner's invite code ([JoinSource.code]) or just signed up in the app
/// with a confirmed e-mail and has no shop yet ([JoinSource.signup]).
class JoinRequest {
  const JoinRequest({required this.userId, required this.email, this.requestedAt, this.source = JoinSource.code});
  final String userId;
  final String email;
  final DateTime? requestedAt;
  final JoinSource source;

  bool get isSignup => source == JoinSource.signup;

  factory JoinRequest.fromJson(Map<String, Object?> j) => JoinRequest(
    userId: j['user_id'] as String,
    email: (j['email'] as String?) ?? '',
    requestedAt: dtOrNull(j['requested_at']),
    // Servers before v1.3.2 send no source: those are all code requests.
    source: j['source'] == 'signup' ? JoinSource.signup : JoinSource.code,
  );
}

enum JoinSource { code, signup }

/// New one-time join code for the QR invite (6 unambiguous characters).
String newInviteCode([Random? rng]) {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = rng ?? Random.secure();
  return String.fromCharCodes([for (var i = 0; i < 6; i++) chars.codeUnitAt(r.nextInt(chars.length))]);
}

/// Seen by `access_status` within this window = «متصل هلق» (the apps call it
/// every ~5 minutes while open). Same 6 minutes as `admin_presence()`.
const presenceOnlineWindow = Duration(minutes: 6);

/// True when [lastSeen] is within [presenceOnlineWindow] of [now].
bool presenceOnline(DateTime? lastSeen, DateTime now) =>
    lastSeen != null && now.difference(lastSeen) < presenceOnlineWindow;

/// One account in the developer's «المتصلين» card (`admin_presence`):
/// a shop member, or a sign-up waiting for approval ([pending]).
class PresenceEntry {
  const PresenceEntry({
    required this.email,
    this.role,
    this.shopName,
    this.lastSeen,
    this.build,
    this.platform,
    this.online = false,
    this.userId,
  });
  final String email;

  /// Account id (null for an invited e-mail that never signed up).
  final String? userId;

  /// Null for a pending account.
  final Role? role;
  final String? shopName;
  final DateTime? lastSeen;
  final int? build;

  /// `windows` / `android` / `ios` (as the app registered it).
  final String? platform;

  /// Server verdict (seen within [presenceOnlineWindow] by the server clock).
  final bool online;

  bool get pending => role == null;

  factory PresenceEntry.fromJson(Map<String, Object?> j) {
    final r = j['role'] as String?;
    return PresenceEntry(
      email: (j['email'] as String?) ?? '',
      userId: j['user_id'] as String?,
      role: r == null || r == 'pending' ? null : Role.fromKey(r),
      shopName: j['shop_name'] as String?,
      lastSeen: dtOrNull(j['last_seen']),
      build: (j['build'] as num?)?.toInt(),
      platform: j['platform'] as String?,
      online: j['online'] == true,
    );
  }
}
