import 'dart:math';

import '../contracts.dart';
import '../watch.dart';
import 'fake_backend.dart';

/// In-memory license with a settable state (tests / demo).
class FakeLicenseService implements LicenseService {
  FakeLicenseService(AppClock clock) : _s = LicenseState(info: LicenseInfo.permanent, checkedAt: clock.now());
  LicenseState _s;
  final _hub = ChangeHub();
  int refreshes = 0;

  @override
  LicenseState get current => _s;
  @override
  Stream<LicenseState> watch() => _hub.watch(() => _s);

  void set(LicenseState s) {
    _s = s;
    _hub.notify();
  }

  @override
  Future<void> refresh() async => refreshes++;
}

/// Developer control over the in-memory tables (developer sign-in required).
class FakeAdminRepository implements AdminRepository {
  FakeAdminRepository(this.b);
  final FakeBackend b;

  static const shopId = 'shop-demo';
  /// The demo shop's name (a Saudi-base shop's sample names no real shop).
  final shopName = HomeShop.saudi ? 'المحل التجريبي' : 'دار دهب';
  LicenseInfo license = LicenseInfo.permanent;

  /// Developer «مهلة» of the demo shop (mirrored into [FakeBackend.writeLock]).
  DateTime? lockGraceUntil;

  /// Seasonal theme of the demo shop (mirrored into [FakeBackend.seasonalTheme]).
  String? activeTheme;

  /// Every `admin_set_theme` call (tests).
  final themeCalls = <(String, String?)>[];

  /// Member id → e-mail of whoever added it / last successful sign-in.
  final addedBy = <String, String>{};

  void _requireDev() {
    if (!(b.auth.current.user?.isDeveloper ?? false)) throw DataException.permission;
  }

  ShopLicense get _shop => ShopLicense(
    shopId: shopId,
    nameAr: shopName,
    customerNo: 1,
    license: LicenseInfo(
      type: license.type,
      until: license.until,
      active: license.active,
      note: license.note,
      paused: license.paused,
      ownerMessage: license.ownerMessage,
      membersUsed: b.membersT.values.where((m) => m.active && !m.blockedByDeveloper).length,
    ),
    lockGraceUntil: lockGraceUntil,
    activeTheme: activeTheme,
  );

  @override
  Future<ShopLicense> setPaused(String shopId, {required bool paused}) async {
    _requireDev();
    license = license.copyWith(paused: paused);
    b.license.set(LicenseState(info: license, checkedAt: b.clock.now()));
    return _shop;
  }

  @override
  Future<ShopLicense> setOwnerMessage(String shopId, String message) async {
    _requireDev();
    license = license.copyWith(ownerMessage: message.trim());
    b.license.set(LicenseState(info: license, checkedAt: b.clock.now()));
    return _shop;
  }

  /// Notifications sent from the developer panel (tests read it).
  final pushed = <(String, String)>[];

  @override
  Future<int> pushNotify(String shopId, {required String title, required String text}) async {
    _requireDev();
    pushed.add((title, text));
    return 0;
  }

  @override
  Future<ShopLicense> setLockGrace(String shopId, DateTime? until) async {
    _requireDev();
    lockGraceUntil = until;
    await b.writeLock?.setGrace(until);
    return _shop;
  }

  @override
  Future<ShopLicense> setTheme(String shopId, String? themeId) async {
    _requireDev();
    themeCalls.add((shopId, themeId));
    activeTheme = themeIdOrNull(themeId);
    await b.seasonalTheme.setActive(activeTheme);
    return _shop;
  }

  @override
  Future<List<ShopLicense>> shops() async {
    _requireDev();
    return [_shop];
  }

  @override
  Future<ShopLicense> setLicense(String shopId, LicenseInfo l) async {
    _requireDev();
    license = (l.type == LicenseType.permanent ? l.copyWith(until: () => null) : l);
    b.license.set(LicenseState(info: license, checkedAt: b.clock.now()));
    return _shop;
  }

  /// Last `access_status` call per e-mail (tests / demo set it).
  final lastSeen = <String, ({DateTime at, int? build, String? platform})>{};

  /// Every `admin_presence` call (tests).
  int presenceCalls = 0;

  @override
  Future<List<PresenceEntry>> presence() async {
    _requireDev();
    presenceCalls++;
    final now = b.clock.now();
    PresenceEntry row(String email, Role? role, String? shop, String? userId) {
      final s = lastSeen[email.toLowerCase()];
      return PresenceEntry(email: email, userId: userId, role: role, shopName: shop, lastSeen: s?.at, build: s?.build, platform: s?.platform, online: presenceOnline(s?.at, now));
    }

    final rows = [
      for (final m in b.membersT.values) row(m.email, m.role, shopName, m.userId),
      for (final p in pending) row(p.email, null, null, p.id),
    ];
    rows.sort((x, y) {
      if (x.online != y.online) return x.online ? -1 : 1;
      final c = (y.lastSeen ?? DateTime(2000)).compareTo(x.lastSeen ?? DateTime(2000));
      return c != 0 ? c : x.email.compareTo(y.email);
    });
    return rows;
  }

  /// Unconfirmed sign-ups (tests add to it).
  final unconfirmed = <UnconfirmedUser>[];

  /// Sign-ups waiting for approval (tests add to it).
  final pending = <PendingUser>[];

  @override
  Future<List<PendingUser>> pendingUsers() async {
    _requireDev();
    return [...pending];
  }

  @override
  Future<void> approveUser({required String userId, required String shopId, required Role role}) async {
    _requireDev();
    final u = pending.where((x) => x.id == userId).firstOrNull;
    if (u == null) throw DataException.notFound;
    pending.remove(u);
    final id = newId();
    b.membersT[id] = Member(id: id, email: u.email.toLowerCase(), role: role, userId: u.id, createdAt: b.clock.now());
    b.changed();
  }

  /// Sign-ups the developer rejected (user ids).
  final rejected = <String>{};

  @override
  Future<void> rejectUser(String userId) async {
    _requireDev();
    pending.removeWhere((x) => x.id == userId);
    rejected.add(userId);
  }

  @override
  Future<List<UnconfirmedUser>> unconfirmedUsers() async {
    _requireDev();
    return [...unconfirmed];
  }

  @override
  Future<void> confirmEmail(String email) async {
    _requireDev();
    final e = email.trim().toLowerCase();
    final u = unconfirmed.where((x) => x.email.toLowerCase() == e).firstOrNull;
    if (u == null) throw DataException.notFound;
    unconfirmed.remove(u);
    for (final m in b.membersT.values.where((m) => m.email.toLowerCase() == e && m.userId == null).toList()) {
      b.membersT[m.id] = Member(id: m.id, email: m.email, role: m.role, userId: u.id, displayName: m.displayName, active: m.active, createdAt: m.createdAt, addedBy: m.addedBy, accessUntil: m.accessUntil);
    }
    b.changed();
  }

  /// Every `admin_set_password` call (tests). Passwords are kept only here,
  /// like the server keeps only a hash.
  final passwordSets = <({String userId, String password, bool confirmEmail})>[];

  @override
  Future<void> setPassword({required String userId, required String password, bool confirmEmail = false}) async {
    _requireDev();
    if (password.length < adminMinPasswordLength) throw weakPasswordError;
    final known = b.membersT.values.any((m) => m.userId == userId) ||
        pending.any((u) => u.id == userId) ||
        unconfirmed.any((u) => u.id == userId) ||
        b.auth.current.user?.id == userId;
    if (!known) throw DataException.notFound;
    passwordSets.add((userId: userId, password: password, confirmEmail: confirmEmail));
    if (confirmEmail) {
      final u = unconfirmed.where((x) => x.id == userId).firstOrNull;
      if (u != null) await this.confirmEmail(u.email);
    }
  }

  @override
  Future<List<AdminMember>> members(String shopId) async {
    _requireDev();
    final ms = b.membersT.values.toList()
      ..sort((x, y) => (x.createdAt ?? DateTime(2000)).compareTo(y.createdAt ?? DateTime(2000)));
    return [
      for (final m in ms)
        AdminMember(
          member: m,
          addedByEmail: addedBy[m.id],
          lastLoginAt: b.authEventsT.where((e) => e.outcome == AuthOutcome.success && e.email.toLowerCase() == m.email.toLowerCase()).map((e) => e.at).firstOrNull,
        ),
    ];
  }

  Member _copy(Member m, {String? email, Role? role, bool? active, bool? blocked, String? reason, DateTime? Function()? at}) => Member(
    id: m.id,
    email: email ?? m.email,
    role: role ?? m.role,
    userId: m.userId,
    displayName: m.displayName,
    active: active ?? m.active,
    createdAt: m.createdAt,
    blockedByDeveloper: blocked ?? m.blockedByDeveloper,
    blockedReason: reason ?? m.blockedReason,
    blockedAt: at != null ? at() : m.blockedAt,
    addedBy: m.addedBy,
    accessUntil: m.accessUntil,
  );

  @override
  Future<void> setBlocked(String memberId, {required bool blocked, String reason = ''}) async {
    _requireDev();
    final m = b.membersT[memberId];
    if (m == null) throw DataException.notFound;
    b.membersT[memberId] = _copy(m, blocked: blocked, reason: blocked ? reason.trim() : '', at: () => blocked ? b.clock.now() : null);
    b.changed();
  }

  @override
  Future<void> saveMember({required String shopId, String? memberId, required String email, required Role role, bool active = true}) async {
    _requireDev();
    final e = email.trim().toLowerCase();
    if (b.developerEmails.contains(e)) throw const DataException('reserved', 'هذا البريد خاص بالمطوّر');
    if (memberId == null) {
      if (b.membersT.values.any((m) => m.email.toLowerCase() == e)) throw const DataException('conflict', 'هذا البريد مضاف من قبل');
      final m = Member(id: newId(), email: e, role: role, active: active, createdAt: b.clock.now());
      b.membersT[m.id] = m;
      addedBy[m.id] = b.auth.current.user!.email;
    } else {
      final m = b.membersT[memberId];
      if (m == null) throw DataException.notFound;
      b.membersT[memberId] = _copy(m, email: e, role: role, active: active);
    }
    b.changed();
  }

  @override
  Future<void> removeMember(String memberId) async {
    _requireDev();
    if (b.membersT.remove(memberId) == null) throw DataException.notFound;
    b.changed();
  }

  @override
  Future<List<AuthEvent>> authEvents([AuthEventFilter filter = const AuthEventFilter()]) async {
    _requireDev();
    final now = b.clock.now();
    return b.authEventsT.where((e) => filter.matches(e, now)).take(filter.limit).toList();
  }
}

/// Records an attempt the way `log_auth_event` does (newest first).
void recordFakeAuthEvent(FakeBackend b, String email, String provider, AuthOutcome outcome, {bool developer = false, String detail = ''}) {
  b.authEventsT.insert(
    0,
    AuthEvent(id: newId(), at: b.clock.now(), email: email, provider: provider, outcome: outcome, platform: 'demo', appVersion: '1.1.0', developer: developer, detail: detail),
  );
}

/// Owner invite codes and join requests over the in-memory tables.
class FakeInvitesRepository implements InvitesRepository {
  FakeInvitesRepository(this.b);
  final FakeBackend b;

  /// code → expiry; used codes are removed.
  final codes = <String, DateTime>{};
  final open = <JoinRequest>[];

  /// User id → shop name of a request the owner rejected.
  final rejectedBy = <String, String>{};
  Random rng = Random(7);

  @override
  Future<String> create() async {
    b.require((r) => r.canManageMembers);
    String code;
    do {
      code = newInviteCode(rng);
    } while (codes.containsKey(code));
    codes[code] = b.clock.now().add(const Duration(days: 7));
    return code;
  }

  @override
  Future<List<JoinRequest>> requests() async {
    b.require((r) => r.canManageMembers);
    // + confirmed sign-ups without a shop (not rejected by the developer or this owner).
    final signups = [
      for (final p in b.admin.pending)
        if (p.confirmed && !b.admin.rejected.contains(p.id) && !rejectedBy.containsKey(p.id) && !open.any((x) => x.userId == p.id))
          JoinRequest(userId: p.id, email: p.email.toLowerCase(), requestedAt: p.createdAt, source: JoinSource.signup),
    ];
    return [...open, ...signups]..sort((x, y) => (y.requestedAt ?? DateTime(0)).compareTo(x.requestedAt ?? DateTime(0)));
  }

  @override
  Future<void> approve(String userId, Role role, {String? accessUntil}) async {
    b.require((r) => r.canManageMembers);
    if (!ownerGrantableRoles.contains(role)) throw DataException.permission;
    final j = open.where((x) => x.userId == userId).firstOrNull ?? _signup(userId);
    if (j == null) throw DataException.notFound;
    open.remove(j);
    b.admin.pending.removeWhere((p) => p.id == userId);
    final id = newId();
    b.membersT[id] = Member(id: id, email: j.email, role: role, userId: userId, createdAt: b.clock.now(), accessUntil: accessUntil);
    b.wrote('members', 'upsert', {'id': id, 'email': j.email, 'role': role.key, 'access_until': accessUntil});
    b.changed();
  }

  @override
  Future<void> reject(String userId) async {
    b.require((r) => r.canManageMembers);
    final j = open.where((x) => x.userId == userId).firstOrNull ?? _signup(userId);
    if (j == null) throw DataException.notFound;
    open.remove(j);
    rejectedBy[userId] = b.admin.shopName;
  }

  @override
  Future<List<UnconfirmedStaff>> unconfirmed() async {
    b.require((r) => r.canManageMembers);
    Member? row(String email) => b.membersT.values.where((m) => m.email.toLowerCase() == email.toLowerCase()).firstOrNull;
    final list = [
      for (final u in b.admin.unconfirmed)
        if ((!u.invited || row(u.email) != null) && row(u.email)?.role != Role.owner)
          UnconfirmedStaff(userId: u.id, email: u.email.toLowerCase(), createdAt: u.createdAt, memberId: row(u.email)?.id, memberRole: row(u.email)?.role),
    ];
    return list..sort((x, y) => (y.createdAt ?? DateTime(0)).compareTo(x.createdAt ?? DateTime(0)));
  }

  @override
  Future<void> confirmAccount(String userId, Role role, {String? accessUntil}) async {
    b.require((r) => r.canManageMembers);
    if (!ownerGrantableRoles.contains(role)) throw DataException.permission;
    final u = (await unconfirmed()).where((x) => x.userId == userId).firstOrNull;
    if (u == null) throw const DataException('not_found', 'الحساب لم يعد بانتظار التأكيد');
    b.admin.unconfirmed.removeWhere((x) => x.id == userId);
    final old = u.memberId == null ? null : b.membersT[u.memberId];
    final id = old?.id ?? newId();
    b.membersT[id] = Member(id: id, email: u.email, role: role, userId: userId, displayName: old?.displayName ?? '', createdAt: old?.createdAt ?? b.clock.now(), addedBy: old?.addedBy, accessUntil: accessUntil);
    b.wrote('members', 'upsert', {'id': id, 'email': u.email, 'role': role.key, 'access_until': accessUntil});
    b.changed();
  }

  /// A sign-up the owner may still take in (see [requests]).
  JoinRequest? _signup(String userId) {
    final p = b.admin.pending.where((x) => x.id == userId).firstOrNull;
    if (p == null || !p.confirmed || b.admin.rejected.contains(userId) || rejectedBy.containsKey(userId)) return null;
    return JoinRequest(userId: p.id, email: p.email.toLowerCase(), requestedAt: p.createdAt, source: JoinSource.signup);
  }

  @override
  Future<String> redeem(String code) async {
    final st = b.auth.current;
    final email = st.email;
    if (st.status != AuthStatus.notMember || email == null) throw DataException.permission;
    final c = code.trim().toUpperCase();
    final exp = codes[c];
    if (exp == null || exp.isBefore(b.clock.now())) throw const DataException('invalid_code', 'رمز الدعوة خاطئ أو منتهٍ');
    codes.remove(c);
    final uid = fakeUserId(email);
    open
      ..removeWhere((x) => x.userId == uid)
      ..add(JoinRequest(userId: uid, email: email, requestedAt: b.clock.now()));
    rejectedBy.remove(uid);
    b.auth.refreshPending();
    return b.admin.shopName;
  }
}

/// User id of a demo account (no real auth in the fake).
String fakeUserId(String email) => 'u-${email.trim().toLowerCase()}';

/// «الدعم الفني» in the demo: only the shop owner (never the developer, even
/// one holding an owner row) may change it — like `owner_set_support_access`.
class FakeSupportAccess implements SupportAccessService {
  FakeSupportAccess(this.b);
  final FakeBackend b;

  @override
  Stream<bool> watch() => b.supportAccess.watch();

  @override
  bool get visible => b.supportAccess.visible;

  @override
  Future<void> setVisible(bool visible) async {
    final u = b.auth.current.user;
    if (u == null || u.isDeveloper || u.role != Role.owner) throw DataException.permission;
    await b.supportAccess.set(visible);
  }
}
