import 'package:gold_core/gold_core.dart' show tx, tr;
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
  String get initial => displayName.isEmpty ? tr('؟') : displayName.characters0;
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

  /// The password was right; the account's second code (TOTP) is still missing.
  needsCode,
}

class AuthState {
  const AuthState(this.status, {this.user, this.email, this.reason = '', this.deviceState = 'ok', this.joinShop, this.joinRejected = false, this.rejected = false});
  const AuthState.unknown() : this(AuthStatus.unknown);
  const AuthState.signedOut() : this(AuthStatus.signedOut);

  final AuthStatus status;
  final AppUser? user;

  /// For [AuthStatus.notMember] / [AuthStatus.blocked]: the e-mail that tried.
  final String? email;

  /// For [AuthStatus.blocked]: the developer's reason (may be empty).
  final String reason;

  /// For [AuthStatus.blocked]: why, from the server (v157 `device_state`):
  /// `pending` / `unregistered` / `blocked` = this device, `owner_locked` =
  /// the owner shut the account; `ok` = the developer blocked the account.
  final String deviceState;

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
      o.email == email && o.reason == reason && o.deviceState == deviceState && o.joinShop == joinShop && o.joinRejected == joinRejected && o.rejected == rejected;
  Role? get role => user?.role;

  /// Shut by the server's device rules, not by the developer's member block.
  bool get deviceShut => status == AuthStatus.blocked && deviceState != 'ok';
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

  /// The second sign-in code was wrong or too old.
  wrongCode,
  emailNotConfirmed,
  network,
  cancelled,
  notConfigured,
  other,
}

/// «بانتظار الموافقة» screen title.
String get pendingApprovalAr => tr('حسابك بانتظار الموافقة');

/// Shown to members blocked by the developer.
String get blockedMessageAr => tr('حسابك موقوف — تواصل مع المطوّر');

/// The developer's own words in the server's «هالجهاز محظور (…)»; empty when
/// there are none (the screen's title already says the device is blocked).
String deviceBlockReason(String reason) {
  final m = RegExp(r'^هالجهاز محظور[^(]*(?:\((.*)\))?$', dotAll: true).firstMatch(reason.trim());
  return m == null ? reason : (m[1] ?? '').trim();
}

/// Title and text of the block screen for [AuthState.deviceState].
(String, String?) blockedTexts(AuthState? a) => switch (a?.deviceState) {
  'pending' => (
    tx('جهاز جديد بانتظار الموافقة', 'جهاز جديد بانتظار الموافقة'),
    tx('يجب أن يوافق صاحب المحل أو المطوّر على هذا الجهاز، ثم اضغط «تحديث».', 'يجب أن يوافق صاحب المحل أو المطوّر على هذا الجهاز، ثم اضغط «تحديث».'),
  ),
  'unregistered' => (
    tx('تعذّر التعرّف على هذا الجهاز', 'تعذّر التعرّف على هذا الجهاز'),
    tx('تأكد من النت واضغط «تحديث».', 'تأكد من الاتصال واضغط «تحديث».'),
  ),
  'blocked' => (tx('هذا الجهاز محظور', 'هذا الجهاز محظور'), tx('تواصل مع صاحب المحل أو المطوّر.', 'تواصل مع صاحب المحل أو المطوّر.')),
  'owner_locked' => (tx('حسابك مقفل', 'حسابك مقفل'), tx('أقفل صاحب المحل هذا الحساب — تواصل معه.', 'أقفل صاحب المحل هذا الحساب — تواصل معه.')),
  _ => (blockedMessageAr, null),
};

/// Shown to members whose access date (set by the owner) has passed.
String get accessExpiredAr => tx('انتهت صلاحيتك بالمحل — تواصل مع صاحب المحل', 'انتهت صلاحيتك في المحل — تواصل مع صاحب المحل');

/// Full-screen text when the shop license is suspended or expired.
String get licenseStoppedAr => tr('الترخيص موقوف — تواصل مع المطوّر');

class AuthException implements Exception {
  const AuthException(this.kind, [this.detail = '']);
  final AuthErrorKind kind;
  final String detail;

  String get messageAr => switch (kind) {
    AuthErrorKind.unknownEmail => tx('هذا البريد غير مسجّل في المحل — اطلب من صاحب المحل إضافتك', 'هذا البريد الإلكتروني غير مسجّل في المحل — اطلب من صاحب المحل إضافتك'),
    AuthErrorKind.pendingApproval => pendingApprovalAr,
    AuthErrorKind.blocked => blockedMessageAr,
    AuthErrorKind.expired => accessExpiredAr,
    AuthErrorKind.wrongPassword => tx('كلمة السر غلط', 'كلمة المرور غير صحيحة'),
    AuthErrorKind.wrongCode => tr('الرمز غير صحيح'),
    AuthErrorKind.emailNotConfirmed => tx('أكّد بريدك من الرسالة التي وصلتك ثم أعد المحاولة', 'أكّد بريدك الإلكتروني من الرسالة التي وصلتك ثم حاول مرة أخرى'),
    AuthErrorKind.network => tx('لا يوجد اتصال — حاول بعد قليل', 'لا يوجد اتصال بالإنترنت — حاول بعد قليل'),
    AuthErrorKind.cancelled => tx('أُلغي تسجيل الدخول', 'أُلغي تسجيل الدخول'),
    AuthErrorKind.notConfigured => tx('الدخول بحساب Google لم يُفعَّل بعد', 'الدخول بحساب Google غير مفعّل بعد'),
    AuthErrorKind.other => detail.isNotEmpty ? detail : tx('حدث خطأ، حاول مرة أخرى', 'حدث خطأ، حاول مرة أخرى'),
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
  String get labelAr => pending == 0 ? tx('جميع البيانات متزامنة', 'جميع البيانات متزامنة') : (pending == 1 ? tx('عملية واحدة بانتظار الاتصال', 'عملية واحدة بانتظار الاتصال') : tx('$pending عمليات بانتظار الاتصال', tr('{0} عمليات بانتظار الاتصال', [pending])));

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
