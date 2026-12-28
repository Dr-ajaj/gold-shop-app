/// Data-layer contracts every feature codes against.
///
/// * Reads are `watch…` streams: they emit the current value immediately and
///   again after every local or remote change (offline-first: the local cache
///   answers first, the server refreshes it).
/// * Mutations are `Future`s that complete once the write is safely stored
///   locally (queued for sync when offline). They throw [DataException]
///   (e.g. [DataException.permission]) when the role may not do it.
/// * Ids are generated on the device (`Sale.create`, `newId()`…).
///
/// Get them through Riverpod: `ref.watch(salesRepoProvider)` etc. (see
/// `providers.dart`). Without a backend the providers serve [FakeBackend]
/// seeded with the PDF demo data, so UI runs right away.
library;

import 'package:gold_core/gold_core.dart';

import 'models/admin.dart';
import 'models/common.dart';
import 'models/devices.dart';
import 'models/diamond.dart';
import 'models/draft_row.dart';
import 'models/piece.dart';
import 'models/prices.dart';
import 'models/records.dart';
import 'models/sale.dart';
import 'models/session.dart';
import 'models/settings.dart';
import 'models/tools.dart';

export 'package:gold_core/gold_core.dart';

export 'models/admin.dart';
export 'models/common.dart';
export 'models/devices.dart';
export 'models/diamond.dart';
export 'models/season.dart';
export 'models/draft_row.dart';
export 'models/home_shop.dart';
export 'models/piece.dart';
export 'models/prices.dart';
export 'models/paid_by.dart';
export 'models/records.dart';
export 'models/sale.dart';
export 'models/session.dart';
export 'models/settings.dart';
export 'models/tools.dart';

abstract interface class SalesRepository {
  /// Non-deleted sales, newest first (date desc, then createdAt desc).
  /// Sales role: only its own sales of today (RLS).
  Stream<List<Sale>> watchSales({DateRange? range, String? customerId});
  Stream<Sale?> watchSale(String id);

  /// Stores the sale and its payment lines. If `debtUsd > 0` and a customer is
  /// set, it shows up as a [Debt] of that customer.
  Future<Sale> add(Sale sale);

  /// Several records that belong together (a basket, an exchange with its old
  /// gold): the server saves all of them or none.
  Future<void> addAll(List<Sale> sales, {Purchase? oldGold});
  Future<Sale> update(Sale sale);

  /// Soft delete (`deleted_at`).
  Future<void> delete(String id);
}

abstract interface class PurchasesRepository {
  Stream<List<Purchase>> watchPurchases({DateRange? range});
  Future<Purchase> add(Purchase p);
  Future<Purchase> update(Purchase p);
  Future<void> delete(String id);
}

/// «الكسر» (REFERENCE §26): scrap purchases, apart from [PurchasesRepository].
/// Writes need the shop's `scrap` tool open.
abstract interface class ScrapRepository {
  Stream<List<ScrapPurchase>> watchScrap({DateRange? range});
  Future<ScrapPurchase> add(ScrapPurchase s);
  Future<ScrapPurchase> update(ScrapPurchase s);
  Future<void> delete(String id);
}

/// «الورشة» (REFERENCE §26): workshops and their moves. Writes need the
/// shop's `workshop` tool open.
abstract interface class WorkshopRepository {
  Stream<List<Workshop>> watchWorkshops();
  Stream<List<WorkshopMove>> watchMoves({String? workshopId});
  Future<Workshop> saveWorkshop(Workshop w);
  Future<void> deleteWorkshop(String id);
  Future<WorkshopMove> addMove(WorkshopMove m);
  Future<void> deleteMove(String id);
}

abstract interface class OrdersRepository {
  Stream<List<ShopOrder>> watchOrders(OrderKind kind);
  Future<ShopOrder> save(ShopOrder o);
  Future<void> delete(String id);
}

abstract interface class CustomersRepository {
  /// Sorted by name.
  Stream<List<Customer>> watchCustomers();
  Stream<Customer?> watchCustomer(String id);

  /// Every customer with debt/paid totals, sorted by balance desc then name.
  Stream<List<CustomerBalance>> watchBalances();

  /// Debts of [customerId], newest first: sales with debtUsd > 0 plus
  /// standalone debts ([CustomerDebt]).
  Stream<List<Debt>> watchDebts(String customerId);
  Stream<List<DebtPayment>> watchDebtPayments(String customerId);

  /// Every debt payment made on days in [range] (all customers, by `paidAt`
  /// local day); used by the daily cash close.
  Stream<List<DebtPayment>> watchAllDebtPayments({DateRange? range});

  /// Standalone debt (not tied to a sale).
  Future<CustomerDebt> addDebt(CustomerDebt d);
  Future<void> deleteDebt(String id);

  Future<Customer> add(Customer c);
  Future<Customer> update(Customer c);
  Future<void> delete(String id);

  /// Deletes the customer and every record of theirs for good: debt payments,
  /// standalone debts, sales (with payment lines) and purchases. Owner/manager.
  Future<void> deleteWithRecords(String id);

  Future<DebtPayment> addDebtPayment(DebtPayment p);
  Future<void> deleteDebtPayment(String id);
}

abstract interface class ExpensesRepository {
  Stream<List<Expense>> watchExpenses({DateRange? range});
  Future<Expense> add(Expense e);
  Future<Expense> update(Expense e);
  Future<void> delete(String id);
}

abstract interface class CashClosesRepository {
  Stream<List<CashClose>> watchCloses({DateRange? range});

  /// Latest close of [date], or null.
  Stream<CashClose?> watchForDate(String date);
  Future<CashClose> add(CashClose c);
}

abstract interface class StockRepository {
  /// Opening stock (grams) per karat; missing karats = 0.
  Stream<Map<int, double>> watchOpening();
  Future<void> setOpening(int karat, double grams);
}

/// «المعروضات»: the pieces on display (photo, name, weight, making charge).
/// Offered by Saudi shops and the showcase account; apart from the karat stock.
abstract interface class PiecesRepository {
  /// Pieces not sold yet, newest number first.
  Stream<List<ShopPiece>> watchAvailable();

  /// Why no more pieces fit in the shop's version (Arabic); null = they do.
  String? get addBlocked;

  /// Adds or updates; a new piece gets the next number. Refused
  /// (`feature_limit`) over the shop's limits (v162).
  Future<ShopPiece> save(ShopPiece p);
  Future<void> delete(String id);

  /// [saleId] took the piece; deleting or returning that sale frees it.
  Future<void> markSold(String id, String saleId);

  /// A piece with this tag code or number exists but can't be sold now (sold,
  /// or in another branch).
  Future<bool> isGone(String code);
}

/// «المسودات»: sales typed but not issued, as the form saved them.
abstract interface class SaleDraftsRepository {
  /// Newest first. Staff see their own; owner and manager see all.
  Stream<List<DraftRow>> watchDrafts();

  /// Adds [d], or replaces the draft with the same id.
  Future<void> save(DraftRow d);
  Future<void> delete(String id);
}

abstract interface class MembersRepository {
  /// Owner/manager see everyone; others only themselves (RLS).
  Stream<List<Member>> watchMembers();

  /// Adds a pending member; they become active on first sign-in with [email].
  /// [accessUntil] (`yyyy-MM-dd`, inclusive) limits access; null = open.
  /// Owner role is granted by the developer only.
  Future<Member> invite({required String email, required Role role, String displayName = '', String? accessUntil});
  Future<Member> update(Member m);
  Future<void> remove(String memberId);
}

abstract interface class ActivityRepository {
  /// Newest first.
  Stream<List<ActivityEntry>> watchActivity({int limit = 200});

  /// Only login/logout are written by the client; the rest come from DB triggers.
  Future<void> log(ActivityAction action);
}

abstract interface class SettingsRepository {
  Stream<ShopSettings> watchSettings();
  ShopSettings get current;
  Future<void> save(ShopSettings s);
}

/// Records of the diamond package's tools (owner and managers).
abstract interface class DiamondRepository {
  Stream<List<Occasion>> watchOccasions();
  Future<void> saveOccasion(Occasion o);
  Future<void> deleteOccasion(String id);
  Stream<List<PriceTarget>> watchTargets();
  Future<void> saveTarget(PriceTarget t);
  Future<void> deleteTarget(String id);

  Stream<List<ShowLink>> watchLinks();
  Future<void> saveLink(ShowLink l);
  Future<void> deleteLink(String id);
}

abstract interface class PriceSnapshotsRepository {
  /// Latest gold-bearing and fx-bearing snapshot (may be the same row).
  Stream<({PriceSnapshot? gold, PriceSnapshot? fx})> watchLatest();
  Stream<List<PriceSnapshot>> watchHistory({int limit = 50});

  /// The last gold price stored before [t]; null = none, or no way to ask now.
  Future<PriceSnapshot?> lastGoldBefore(DateTime t);
  Future<void> add(PriceSnapshot s);
}

/// Live prices: gold USD/g per karat from sp-today, USD/SYP from the Telegram
/// channel, optional manual override, last-updated and failure states.
abstract interface class PricesService {
  Stream<PricesState> watch();
  PricesState get current;

  /// Fetch both sources now. Never throws: failures land in the state, and the
  /// last snapshot stays on screen.
  Future<void> refresh();

  /// Manual override (owner/manager). Null leaves that part unchanged.
  Future<void> setManual({Map<int, KaratPrice>? gold, FxRate? fx});

  /// Back to fetched prices.
  Future<void> clearManual();

  /// The app moved to another [Market] (`AppMarket.current`): show that
  /// market's stored prices and fetch its own.
  void marketChanged();
}

abstract interface class AuthService {
  Stream<AuthState> watch();
  AuthState get current;

  /// Throws [AuthException] ([AuthErrorKind.unknownEmail] when the e-mail is
  /// not a member of this shop).
  Future<AppUser> signInWithEmail(String email, String password);

  /// Opens Google via Supabase OAuth; completes when the session arrives.
  Future<AppUser> signInWithGoogle();

  /// Creates an e-mail/password account. Returns true when the user must
  /// confirm the e-mail first (no session yet).
  Future<bool> signUpWithEmail(String email, String password);

  /// Sends a password-reset e-mail.
  Future<void> resetPassword(String email);

  /// New password for the signed-in user (current session).
  Future<void> changePassword(String newPassword);

  /// Starts an e-mail change; Supabase sends a confirmation e-mail first.
  Future<void> changeEmail(String newEmail);
  Future<void> signOut();

  /// Second sign-in code while [AuthStatus.needsCode]. Throws [AuthException]
  /// ([AuthErrorKind.wrongCode]).
  Future<void> verifyCode(String code);

  /// Asks the server again who this account is (e.g. «بانتظار الموافقة» →
  /// approved). Never throws.
  Future<void> recheck();
}

/// Owner invite codes (QR / link) and the join requests they create.
/// Online only; failures throw [DataException].
abstract interface class InvitesRepository {
  /// Owner: registers a new one-time code for his shop (valid 7 days).
  Future<String> create();

  /// Owner: accounts that used one of his codes and wait for approval, newest first.
  Future<List<JoinRequest>> requests();

  /// Owner: gives [userId] access with a staff [role] (never owner).
  Future<void> approve(String userId, Role role, {String? accessUntil});
  Future<void> reject(String userId);

  /// Owner («حسابات غير مؤكدة», switch `staff_confirm`): sign-ups that never
  /// confirmed their e-mail and may join this shop, newest first.
  Future<List<UnconfirmedStaff>> unconfirmed();

  /// Owner: confirms [userId]'s e-mail and gives it a staff [role] (never owner).
  Future<void> confirmAccount(String userId, Role role, {String? accessUntil});

  /// Signed-in account without access: asks to join the shop of [code].
  /// Returns that shop's name.
  Future<String> redeem(String code);
}

/// «الدعم الفني» (وضع الخصوصية): whether the shop owner lets tech support
/// (the developer account) see the shop's numbers. Default false = hidden.
abstract interface class SupportAccessService {
  /// Current value, then every change (server answers via `access_status`).
  Stream<bool> watch();
  bool get visible;

  /// The shop OWNER only (`owner_set_support_access`). Anyone else — managers,
  /// staff and the developer included — gets [DataException.permission].
  Future<void> setVisible(bool visible);
}

/// Permission helpers for the current user (false when signed out).
extension AuthPermissions on AuthService {
  AppUser? get user => current.user;
  Role? get role => current.user?.role;
  bool get canAddSales => role?.canAddSales ?? false;
  bool get canEditSales => role?.canEditSales ?? false;
  bool get canSeeReports => role?.canSeeReports ?? false;
  bool get canManageMembers => role?.canManageMembers ?? false;
  bool get canManagePurchases => role?.canManagePurchases ?? false;
  bool get canEditSettings => role?.canEditSettings ?? false;
  bool get canEditPrices => role?.canEditPrices ?? false;
}

/// Offline queue status.
abstract interface class SyncService {
  Stream<SyncState> watch();
  SyncState get current;

  /// Short messages about a write the server did not take.
  Stream<String> get notices;

  /// Push queued writes and pull fresh data now.
  Future<void> syncNow();
}

/// Free (sideloaded, 7-day) iOS build. Hidden on Android/Windows.
abstract interface class FreeVersionService {
  /// True on iOS builds that carry an embedded.mobileprovision.
  bool get supported;

  /// Null when unknown / not supported.
  Future<FreeExpiry?> expiry();

  /// Starts SideStore's refresh (via the one-time Shortcut, else opens
  /// `sidestore://`). False if neither can be opened.
  Future<bool> renew();
}

/// License of the signed-in member's shop, cached on the device for the
/// offline grace ([licenseOfflineGrace]).
abstract interface class LicenseService {
  Stream<LicenseState> watch();
  LicenseState get current;

  /// Re-checks license and membership with the server (start / resume).
  /// Never throws: offline keeps the cached state.
  Future<void> refresh();
}

/// Shortest password `admin_set_password` accepts (same as sign-up).
const adminMinPasswordLength = 6;

/// `admin_set_password` refused a short password.
const weakPasswordError = DataException('weak_password', 'يجب ألا تقل كلمة السر عن 6 أحرف', 'يجب ألا تقل كلمة المرور عن 6 أحرف');

/// Developer-only control (security-definer RPCs; RLS rejects everyone else).
/// Online only; failures throw [DataException].
abstract interface class AdminRepository {
  Future<List<ShopLicense>> shops();
  /// Type, last day, active and note.
  Future<ShopLicense> setLicense(String shopId, LicenseInfo license);

  /// Temporary pause («إيقاف مؤقت») / resume («استئناف»).
  Future<ShopLicense> setPaused(String shopId, {required bool paused});

  /// Message the owner sees as a dismissible banner ('' clears it).
  Future<ShopLicense> setOwnerMessage(String shopId, String message);

  /// «إشعار للموبايل» (v144): a notification to every phone/browser of the
  /// shop that turned notifications on. Returns how many devices it went to.
  Future<int> pushNotify(String shopId, {required String title, required String text});

  /// «مهلة»: until [until] the shop's apps keep writing although offline for
  /// more than 10 days or on an older build (local lock and server GS426 guard
  /// are relaxed). Null cancels it. Never shown to owners / staff.
  Future<ShopLicense> setLockGrace(String shopId, DateTime? until);

  /// Seasonal theme of the shop ('winter'), null ends it. The shop's apps
  /// pick it up with `access_status` (within minutes, no update needed).
  Future<ShopLicense> setTheme(String shopId, String? themeId);

  /// Every member of [shopId] with who added them and the last successful sign-in.
  Future<List<AdminMember>> members(String shopId);
  Future<void> setBlocked(String memberId, {required bool blocked, String reason = ''});

  /// Adds ([memberId] null) or updates a member of [shopId].
  Future<void> saveMember({required String shopId, String? memberId, required String email, required Role role, bool active = true});
  Future<void> removeMember(String memberId);

  /// Sign-ups that never confirmed their e-mail.
  Future<List<UnconfirmedUser>> unconfirmedUsers();

  /// Confirms [email] (links a pending member row with it).
  Future<void> confirmEmail(String email);

  /// Sets a new password for the account [userId] (owner, staff or sign-up)
  /// — old passwords cannot be read, only replaced. At least
  /// [adminMinPasswordLength] characters (else `weak_password`). With
  /// [confirmEmail] the e-mail is confirmed too. The account's other
  /// sessions are signed out. Developer only.
  Future<void> setPassword({required String userId, required String password, bool confirmEmail = false});

  /// Confirmed sign-ups with no membership in any shop and not rejected, newest first.
  Future<List<PendingUser>> pendingUsers();

  /// Gives [userId] (e-mail already confirmed) access to [shopId] with [role] right away.
  Future<void> approveUser({required String userId, required String shopId, required Role role});

  /// Hides the sign-up from the pending list (no access).
  Future<void> rejectUser(String userId);

  /// «المتصلين»: every member of the shop(s) and every pending account with
  /// when the app last called `access_status` (online = last 6 minutes).
  Future<List<PresenceEntry>> presence();

  /// Newest first.
  Future<List<AuthEvent>> authEvents([AuthEventFilter filter = const AuthEventFilter()]);
}

/// «حماية الأجهزة» (v157), owner only: which devices may open the shop, and
/// locking an employee's account on all of them. Online only.
abstract interface class DevicesService {
  Future<ShopDevices> load();
  Future<ShopDevices> decide(String id, {required bool approve});
  Future<ShopDevices> lockMember(String memberId, {required bool locked});

  /// Ends every session of the shop except the one asking (v170).
  Future<ShopDevices> signOutOthers();
}
