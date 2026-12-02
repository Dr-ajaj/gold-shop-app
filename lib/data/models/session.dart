import 'records.dart';

/// The signed-in person.
class AppUser {
  const AppUser({required this.id, required this.email, required this.role, this.name = '', this.memberId, this.isDeveloper = false});
  final String id;
  final String email;
  final Role role;
  final String name;
  final String? memberId;

  /// E-mail is in `public.developers` (لوحة المطوّر).
  final bool isDeveloper;

  String get displayName => name.isNotEmpty ? name : email.split('@').first;

  /// First letter for the account chip.
  String get initial => displayName.isEmpty ? '؟' : displayName.characters0;
}

extension on String {
  String get characters0 => String.fromCharCode(runes.first);
}

enum AuthStatus {
  /// Restoring a saved session at startup.
  unknown,
  signedOut,
  signedIn,

  /// Signed in to Supabase but the e-mail is not a member of this shop:
  /// «بانتظار الموافقة» (the session is kept so the account can be approved).
  notMember,

  /// Member blocked by the developer («حسابك موقوف — تواصل مع المطوّر»).
  blocked,

  /// The developer (not a shop member): only لوحة المطوّر.
  developer,

  /// Member whose owner-set access date has passed.
  expired,
}

class AuthState {
  const AuthState(this.status, {this.user, this.email, this.reason = '', this.joinShop, this.joinRejected = false, this.rejected = false});
  const AuthState.unknown() : this(AuthStatus.unknown);
  const AuthState.signedOut() : this(AuthStatus.signedOut);

  final AuthStatus status;
  final AppUser? user;

  /// For [AuthStatus.notMember] / [AuthStatus.blocked]: the e-mail that tried.
  final String? email;

  /// For [AuthStatus.blocked]: the developer's reason (may be empty).
  final String reason;

  /// For [AuthStatus.notMember] («بانتظار الموافقة»): shop whose invite code
  /// this account used (its owner approves), null = waiting for the developer.
  final String? joinShop;

  /// For [AuthStatus.notMember]: the shop owner rejected the request.
  final bool joinRejected;

  /// For [AuthStatus.notMember]: the developer rejected the sign-up.
  final bool rejected;

  bool get isSignedIn => status == AuthStatus.signedIn && user != null;
  bool get isDeveloper => user?.isDeveloper ?? false;

  /// Same status and same user/role (used to skip no-op republishing).
  bool sameAs(AuthState o) =>
      o.status == status && o.user?.id == user?.id && o.user?.role == user?.role && o.user?.isDeveloper == user?.isDeveloper &&
      o.email == email && o.reason == reason && o.joinShop == joinShop && o.joinRejected == joinRejected && o.rejected == rejected;
  Role? get role => user?.role;
}

/// Why a sign-in failed.
enum AuthErrorKind {
  /// «هالإيميل مو مسجّل بالمحل — اطلب من صاحب المحل يضيفك».
  unknownEmail,

  /// Signed in, no access yet: the «بانتظار الموافقة» screen shows instead.
  pendingApproval,

  /// «حسابك موقوف — تواصل مع المطوّر».
  blocked,

  /// «انتهت صلاحيتك بالمحل — تواصل مع صاحب المحل».
  expired,
  wrongPassword,
  emailNotConfirmed,
  network,
  cancelled,
  notConfigured,
  other,
}

/// «بانتظار الموافقة» screen title.
const pendingApprovalAr = 'حسابك بانتظار الموافقة';

/// Shown to members blocked by the developer.
const blockedMessageAr = 'حسابك موقوف — تواصل مع المطوّر';

/// Shown to members whose access date (set by the owner) has passed.
const accessExpiredAr = 'انتهت صلاحيتك بالمحل — تواصل مع صاحب المحل';

/// Full-screen text when the shop license is suspended or expired.
const licenseStoppedAr = 'الترخيص موقوف — تواصل مع المطوّر';

class AuthException implements Exception {
  const AuthException(this.kind, [this.detail = '']);
  final AuthErrorKind kind;
  final String detail;

  String get messageAr => switch (kind) {
    AuthErrorKind.unknownEmail => 'هالإيميل مو مسجّل بالمحل — اطلب من صاحب المحل يضيفك',
    AuthErrorKind.pendingApproval => pendingApprovalAr,
    AuthErrorKind.blocked => blockedMessageAr,
    AuthErrorKind.expired => accessExpiredAr,
    AuthErrorKind.wrongPassword => 'كلمة السر غلط',
    AuthErrorKind.emailNotConfirmed => 'أكّد إيميلك من الرسالة يلي وصلتك وارجع جرّب',
    AuthErrorKind.network => 'ما في نت — جرّب كمان شوي',
    AuthErrorKind.cancelled => 'انلغى تسجيل الدخول',
    AuthErrorKind.notConfigured => 'الدخول بحساب Google لسا ما تفعّل',
    AuthErrorKind.other => detail.isNotEmpty ? detail : 'صار خطأ، جرّب مرة تانية',
  };

  @override
  String toString() => 'AuthException($kind $detail)';
}

/// What each role may do (mirrors the RLS policies and the prototype's `can()`).
extension RolePermissions on Role {
  bool get isAdmin => this == Role.owner || this == Role.manager;
  bool get canAddSales => this != Role.viewer;
  bool get canEditSales => isAdmin;
  bool get canDeleteSales => isAdmin;
  bool get canSeeAllSales => this != Role.sales;
  bool get canManagePurchases => isAdmin;
  bool get canSeeReports => this != Role.sales;
  bool get canSeeCustomers => true;
  bool get canAddCustomers => this != Role.viewer;
  bool get canEditCustomers => isAdmin;
  bool get canRecordDebtPayments => isAdmin;
  bool get canManageExpenses => isAdmin;
  bool get canCloseCash => isAdmin;
  bool get canEditStock => isAdmin;
  bool get canEditPrices => isAdmin;
  bool get canEditSettings => isAdmin;
  bool get canSeeActivity => isAdmin;
  bool get canManageMembers => this == Role.owner;
  bool get canRenewFreeVersion => isAdmin;
}

/// Offline queue state for the sync chip.
class SyncState {
  const SyncState({this.pending = 0, this.online = true, this.syncing = false, this.lastError, this.lastSyncedAt});
  final int pending;
  final bool online;
  final bool syncing;
  final String? lastError;
  final DateTime? lastSyncedAt;

  bool get allSynced => pending == 0;

  /// «كل شي متزامن» / «N عمليات ناطرة النت».
  String get labelAr => pending == 0 ? 'كل شي متزامن' : (pending == 1 ? 'عملية وحدة ناطرة النت' : '$pending عمليات ناطرة النت');

  SyncState copyWith({int? pending, bool? online, bool? syncing, String? Function()? lastError, DateTime? lastSyncedAt}) =>
      SyncState(
        pending: pending ?? this.pending,
        online: online ?? this.online,
        syncing: syncing ?? this.syncing,
        lastError: lastError != null ? lastError() : this.lastError,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      );
}

/// Free (sideloaded) iOS build expiry.
class FreeExpiry {
  const FreeExpiry({required this.expiresAt, required this.now});
  final DateTime expiresAt;
  final DateTime now;
  Duration get left => expiresAt.difference(now);
  int get daysLeft => left.isNegative ? 0 : left.inDays;
  int get hoursLeft => left.isNegative ? 0 : left.inHours % 24;
  bool get expired => left.isNegative;
  bool get soon => left.inDays < 2;
}
