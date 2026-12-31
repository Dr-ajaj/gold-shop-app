import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:async';

import '../../core/config/env.dart';
import '../contracts.dart';
import '../sync/feature_store.dart';
import '../sync/seasonal_theme_store.dart';
import '../sync/support_access_store.dart';
import '../sync/whats_new_store.dart';
import '../avatar/avatar_store.dart';
import '../storage/storage.dart';
import '../support_chat/support_chat.dart';
import '../support_chat/support_session.dart';
import '../devices/device_help.dart';
import '../push/push_service.dart';
import '../sync/write_lock.dart';
import '../watch.dart';
import 'fake_admin.dart';
import 'fake_branches.dart';
import 'fake_chat.dart';
import 'fake_devices.dart';
import 'fake_diamond.dart';
import 'fake_drafts.dart';
import 'fake_pieces.dart';
import 'fake_tools.dart';

/// In-memory backend seeded with the PDF / prototype demo data
/// (demo "today" = 2026-11-05). Every repository and service of
/// `contracts.dart` is available as a field. Permissions follow the
/// signed-in role exactly like the real RLS.
///
/// Demo accounts (any non-empty password):
/// * abdulrahman@dardahab.com — owner (عبد الرحمن)
/// * samer@dardahab.com — sales (سامر)
/// * layla@dardahab.com — viewer (ليلى)
/// Login e-mail of the showcase account (`lib/data/showcase.dart`).
/// The sample's e-mails in a Saudi-base shop (no shop's real names).
const neutralSample = (owner: 'owner@example.com', sales: 'sales@example.com', viewer: 'viewer@example.com');

const showcaseEmail = Env.trial ? 'demo@demo.local' : 'demo@dardahab.demo';

class FakeBackend {
  FakeBackend({AppClock? clock, bool seed = true, Role? signedInAs, bool openTools = false, this.shiftDays = 0, this.showcase = false})
    : clock = clock ?? FixedDayClock(DateTime(2026, 11, 5)) {
    auth = FakeAuthService(this);
    sales = _FakeSales(this);
    purchases = _FakePurchases(this);
    customers = _FakeCustomers(this);
    expenses = _FakeExpenses(this);
    cashCloses = _FakeCashCloses(this);
    stock = _FakeStock(this);
    members = _FakeMembers(this);
    activity = _FakeActivity(this);
    settings = _FakeSettings(this);
    priceSnapshots = _FakeSnapshots(this);
    prices = FakePricesService(this);
    sync = FakeSyncService();
    freeVersion = FakeFreeVersionService(this.clock, paid: showcase);
    license = FakeLicenseService(this.clock);
    admin = FakeAdminRepository(this);
    invites = FakeInvitesRepository(this);
    support = FakeSupportAccess(this);
    storage = FakeStorageService(this);
    supportChat = FakeSupportChat(this);
    supportSessions = FakeSupportSessions(this);
    devices = FakeDevices(enabled: showcase);
    scrap = FakeScrap(this);
    workshops = FakeWorkshops(this);
    orders = FakeOrders(this);
    pieces = FakePieces(this);
    drafts = FakeDrafts(this);
    diamond = FakeDiamond(this);
    if (showcase) branches = BranchStore(this);
    if (seed && showcase) pieces.seed();
    if (seed) _seed();
    if (seed && openTools) _seedTools();
    if (seed && showcase) diamond.seed();
    if (seed) branches?.seed();
    if (showcase) chat = FakeChat(this);
    if (seed) chat?.seed();
    if (signedInAs != null) auth.signInAs(signedInAs);
  }

  final AppClock clock;
  final hub = ChangeHub();

  /// Moves every seeded date forward by this many days (the showcase account
  /// keeps the sample data around the real «today»; tests keep 0).
  final int shiftDays;

  /// «حساب العرض» (REFERENCE): fictional staff names, no «شو الجديد» video.
  final bool showcase;

  String _d(String iso) => isoDate(DateTime.parse(iso).add(Duration(days: shiftDays)));
  DateTime _dt(DateTime t) => t.add(Duration(days: shiftDays));

  /// Amounts inside the activity lines (the Saudi sample writes riyals).
  String _logMoney(double usd) => showcase ? '${f2(usd * 3.75)} ر.س' : '${f2(usd)} \$';
  String _seedMoney(String usd) => showcase ? _logMoney(double.parse(usd)) : '$usd \$';

  /// A Saudi-base shop's sample (previews, the demo): neutral names and
  /// e-mails, nothing of Dar Dahab's (owner, 2026-12-28). Dar Dahab keeps its
  /// own sample. Read when the sample is seeded.
  final bool _neutral = HomeShop.saudi;

  String get _ownerName => showcase ? 'أبو أحمد' : _neutral ? 'المالك' : 'عبد الرحمن';
  String get _salesName => showcase ? 'رامي' : _neutral ? 'موظف المبيعات' : 'سامر';
  String get _viewerEmail => showcase ? 'hiba@demo.local' : _neutral ? neutralSample.viewer : 'layla@dardahab.com';

  late final FakeAuthService auth;
  late final SalesRepository sales;
  late final PurchasesRepository purchases;
  late final CustomersRepository customers;
  late final ExpensesRepository expenses;
  late final CashClosesRepository cashCloses;
  late final StockRepository stock;
  late final MembersRepository members;
  late final ActivityRepository activity;
  late final SettingsRepository settings;
  late final PriceSnapshotsRepository priceSnapshots;
  late final FakePricesService prices;
  late final FakeSyncService sync;
  late final FakeFreeVersionService freeVersion;
  late final FakeLicenseService license;
  late final FakeAdminRepository admin;
  late final FakeInvitesRepository invites;
  late final FakeSupportAccess support;
  late final FakeStorageService storage;
  late final FakeSupportChat supportChat;
  late final FakeSupportSessions supportSessions;
  late final FakeDeviceHelp deviceHelp = FakeDeviceHelp(clock: () => clock.now());
  late final FakeDevices devices;
  late final FakeScrap scrap;
  late final FakeWorkshops workshops;
  late final FakeOrders orders;
  late final FakePieces pieces;
  late final FakeDrafts drafts;
  late final FakeDiamond diamond;

  /// «الأفرع»; only the showcase account has them.
  BranchStore? branches;

  /// «المراسلة»; only the showcase account has it.
  FakeChat? chat;

  /// «فعّل الإشعارات» in the demo: only remembers the tap.
  final FakePush push = FakePush();

  /// Demo accounts created with «إنشاء حساب» (no shop yet until approved).
  final Set<String> accounts = {};

  /// `public.developers` (demo: the developer's e-mail).
  final Set<String> developerEmails = {'dev@dardahab.local'};

  /// The developer's member row is hidden from everyone but himself (server:
  /// `members_select`, v1.35).
  bool hiddenMember(Member m) => developerEmails.contains(m.email.trim().toLowerCase()) && m.userId != auth.current.user?.id;
  final List<AuthEvent> authEventsT = [];

  // ---- tables ----
  final Map<String, Sale> salesT = {};
  final Map<String, Purchase> purchasesT = {};
  final Map<String, Customer> customersT = {};
  final Map<String, DebtPayment> debtPaymentsT = {};
  final Map<String, CustomerDebt> customerDebtsT = {};
  final Map<String, Expense> expensesT = {};
  final Map<String, CashClose> closesT = {};
  final Map<int, double> openingT = {for (final k in karats) k: 0};
  final Map<String, Member> membersT = {};
  final List<ActivityEntry> activityT = [];
  final List<PriceSnapshot> snapshotsT = [];
  final Map<String, ScrapPurchase> scrapT = {};
  final Map<String, Workshop> workshopsT = {};
  final Map<String, ShopOrder> ordersT = {};
  final Map<String, WorkshopMove> workshopMovesT = {};
  ShopSettings settingsV = const ShopSettings();

  Role? get role => auth.current.user?.role;

  /// Local write lock (Supabase backend only; null in the demo / tests).
  WriteLock? writeLock;

  /// Seasonal theme of the demo shop + the «ثلج» switch (in memory).
  final SeasonalThemeStore seasonalTheme = SeasonalThemeStore.memory();

  /// «الدعم الفني» of the demo shop (`shops.support_numbers_visible`, in
  /// memory; default false = numbers hidden from the developer).
  SupportAccessStore supportAccess = SupportAccessStore.memory();

  /// «مفاتيح الأدوات» (v145): open tools (in memory; default none).
  FeatureStore features = FeatureStore.memory();

  /// Asks the server for an older gold price than the ones kept here (real shops).
  Future<PriceSnapshot?> Function(DateTime t)? goldBefore;

  /// «شو الجديد»: release videos offered to the shop (in memory; default none).
  WhatsNewStore whatsNew = WhatsNewStore.memory();

  /// «صورة الحساب» (Saudi base): on the device only here.
  AvatarStore avatars = AvatarStore();

  /// Every local write starts here: role check, then the [writeLock]. Throws
  /// before the cache or the sync queue is touched.
  /// The shop's package keeps [key] open (v172).
  void requireOpen(String key) {
    if (!features.isOpen(key)) throw toolLocked;
  }

  /// The most karats the shop may sell or show (v172), as the server checks:
  /// a karat in use always passes. Row [id] itself does not count.
  void checkKarat(int karat, String id) => checkKarats([(karat, id)]);

  /// Several new rows at once.
  void checkKarats(List<(int, String)> rows) {
    // Since v204 the karats are named, not counted.
    if (features.karatsEnabled case final on?) {
      if (rows.any((r) => !on.contains(r.$1))) throw DataException('feature_limit', karatLockedMessage);
      return;
    }
    final max = features.limit(Features.shopLimits, 'karats');
    if (max == null) return;
    final ids = {for (final (_, id) in rows) id};
    final used = {
      ...features.karatsInUse,
      for (final s in salesT.values) if (!s.isDeleted && !ids.contains(s.id)) s.karat,
      for (final p in pieces.available) if (!ids.contains(p.id)) p.karat,
    };
    for (final (karat, _) in rows) {
      if (!used.contains(karat) && used.length >= max) throw DataException('feature_limit', pieceLimitMessage('karats', max));
      used.add(karat);
    }
  }

  void require(bool Function(Role r) allowed) {
    final r = role;
    if (r == null || !allowed(r)) throw DataException.permission;
    ensureNotHidden();
    ensureWritable();
  }

  /// Refusal for the developer account while the owner keeps the shop's data
  /// hidden («الدعم الفني» off): it may look at the layout, never write.
  static const hiddenWrite = DataException('hidden', 'مخفي بطلب صاحب المحل');

  /// Throws [hiddenWrite] for the developer while the numbers are hidden.
  void ensureNotHidden() {
    final dev = auth.current.user?.isDeveloper ?? false;
    if (dev && !supportAccess.visible) throw hiddenWrite;
  }

  /// Throws the lock's Arabic refusal while writes are locked (the developer
  /// is exempt).
  void ensureWritable() {
    final e = writeLock?.refusal(exempt: auth.current.user?.isDeveloper ?? false);
    if (e != null) throw e;
  }

  void log(ActivityAction a, String entity, String id, String summary) {
    final u = auth.current.user;
    activityT.insert(
      0,
      ActivityEntry(
        id: newId(),
        at: clock.now(),
        action: a,
        userId: u?.id,
        email: u?.email,
        who: u?.displayName ?? '—',
        entity: entity,
        entityId: id,
        summary: summary,
      ),
    );
  }

  void changed() {
    hub.notify();
  }

  /// The record is of the branch on the screen; always true in one shop.
  bool inView(String id) => branches?.visible(id) ?? true;

  /// Called after every local write (the Supabase backend queues it for sync).
  void Function(String table, String kind, Map<String, Object?> row)? writeHook;
  void wrote(String table, String kind, Map<String, Object?> row) {
    branches?.born(table, kind, row);
    writeHook?.call(table, kind, row);
  }

  /// Sample data for the tools preview (all five tools open).
  void _seedTools() {
    features.openForDemo({Features.scrap, Features.workshop, Features.customOrders, Features.repairs, Features.priceAlerts, Features.displayPieces, Features.pieceBarcode, Features.saleDrafts, Features.daySummary, Features.stickers, Features.pieceQr, Features.priceScreen, Features.branches, Features.branchTransfer, Features.ownerPanel, ...Features.diamond});
    if (!showcase) whatsNew.seedForDemo([WhatsNewItem(version: '1.3.19', build: 33, titleAr: tx('أدوات جديدة: الكسر والورشة والتفصيل والتصليح وتنبيه السعر', 'أدوات جديدة: الكسر والورشة والتفصيل والإصلاح وتنبيه السعر'))]);
    final t = _dt(DateTime.utc(2026, 11, 1, 9));
    DateTime at(int h) => t.add(Duration(hours: h));
    workshopsT['w1'] = Workshop(id: 'w1', name: showcase ? 'ورشة الرياض' : 'ورشة أبو سمير', number: '1', phone: showcase ? '0501112222' : '0933111222', lossRate: 0.085, createdAt: at(0));
    workshopsT['w2'] = Workshop(id: 'w2', name: showcase ? 'ورشة جدة' : 'ورشة الأمين', number: '2', phone: showcase ? '0503334444' : '0944333444', createdAt: at(1));
    WorkshopMove mv(String id, String w, String date, MoveKind k, int h, {double weight = 0, double loss = 0, double wage = 0, double amount = 0, String note = ''}) =>
        WorkshopMove(id: id, workshopId: w, date: date, kind: k, karat: k == MoveKind.wagePaid ? null : 21, weight: weight, loss: loss, wage: wage, amount: amount, note: note, createdAt: at(h), createdBy: 'u-owner');
    for (final m in [
      mv('m1', 'w1', _d('2026-11-01'), MoveKind.goldOut, 2, weight: 120),
      mv('m2', 'w1', _d('2026-11-03'), MoveKind.workIn, 50, weight: 78.5, loss: 1.5, wage: 160, note: '12 خاتم'),
      mv('m3', 'w1', _d('2026-11-04'), MoveKind.wagePaid, 74, amount: 100),
      mv('m4', 'w2', _d('2026-11-02'), MoveKind.goldOut, 26, weight: 60),
      mv('m5', 'w2', _d('2026-11-04'), MoveKind.workIn, 75, weight: 59.2, loss: 0.8, wage: 90, note: tx('3 طوق', '3 أطقم')),
    ]) {
      workshopMovesT[m.id] = m;
    }
    ShopOrder o(String id, OrderKind k, String date, String title, OrderStatus st, {String? cust, int? karat, double weight = 0, String problem = '', double deposit = 0, double price = 0, String? due, String? ws}) =>
        ShopOrder(id: id, kind: k, date: date, title: title, customerId: cust, karat: karat, weight: weight, problem: problem, deposit: deposit, price: price, dueDate: due, status: st, workshopId: ws, createdAt: t, createdBy: 'u-owner');
    for (final x in [
      o('o1', OrderKind.custom, _d('2026-11-02'), 'خاتم خطوبة بحجر', OrderStatus.atWorkshop, cust: 'c2', karat: 18, weight: 4, deposit: 150, price: 520, due: _d('2026-11-09'), ws: 'w1'),
      o('o2', OrderKind.custom, _d('2026-11-04'), tx('سنسال باسم "سارة"', 'سلسلة باسم "سارة"'), OrderStatus.fresh, cust: 'c1', karat: 21, weight: 6, deposit: 200, due: _d('2026-11-12')),
      o('o3', OrderKind.custom, _d('2026-10-28'), tx('إسوارة مبرومة', 'أسورة مبرومة'), OrderStatus.ready, karat: 21, weight: 12, deposit: 500, price: 1420, due: _d('2026-11-04'), ws: 'w2'),
      o('r1', OrderKind.repair, _d('2026-11-03'), tx('طوق', 'طقم'), OrderStatus.atWorkshop, cust: 'c1', karat: 21, weight: 8.4, problem: 'القفل مكسور', price: 10, due: _d('2026-11-06'), ws: 'w1'),
      o('r2', OrderKind.repair, _d('2026-11-05'), 'خاتم', OrderStatus.fresh, cust: 'c2', karat: 18, weight: 3.1, problem: 'تصغير قياس', price: 5, due: _d('2026-11-07')),
      o('r3', OrderKind.repair, _d('2026-10-30'), 'حلق', OrderStatus.delivered, karat: 21, weight: 2.2, problem: 'لحام', price: 4, deposit: 4, due: _d('2026-11-01')),
    ]) {
      ordersT[x.id] = x;
    }
    // last month's scrap, so the discount is remembered.
    for (final s in [
      ScrapPurchase(id: 'k1', date: _d('2026-11-04'), karat: 21, goldPrice: 110, mode: ScrapDiscount.perGram, discount: 4, price: 106, weight: 9.3, total: 985.8, createdAt: at(72), createdBy: 'u-owner'),
      ScrapPurchase(id: 'k2', date: _d('2026-11-05'), karat: 18, goldPrice: 94.3, mode: ScrapDiscount.percent, discount: 5, price: 89.585, weight: 4.0, total: 358.34, customerId: 'c1', createdAt: at(98), createdBy: 'u-owner'),
    ]) {
      scrapT[s.id] = s;
    }
    settingsV = settingsV.withPriceAlerts({21: const PriceAlert(above: 104, below: 98)});
  }

  void _seed() {
    final t0 = _dt(DateTime.utc(2026, 11, 4, 8));
    // Saudi sample: paid in riyal, mostly by mada.
    const saudi = [PayMethod.mada, PayMethod.cash, PayMethod.mada, PayMethod.visa, PayMethod.mastercard, PayMethod.mada, PayMethod.tamara];
    PaymentLine paid(double v, int i) => showcase
        ? PaymentLine(method: saudi[i % saudi.length], currency: Currency.sar, amount: v * 3.75, perUsd: 3.75)
        : PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: v);
    Sale s(String id, int dt, String date, double price, double w, double rec, String note, [String? cust, double debt = 0]) =>
        Sale(
          id: id,
          date: date,
          karat: 21,
          price: price,
          weight: w,
          receivedUsd: rec,
          note: note,
          customerId: cust,
          debtUsd: debt,
          payments: [paid(rec, int.parse(id.substring(1)))],
          rate: 154.75,
          createdAt: t0.add(Duration(milliseconds: dt)),
          createdBy: 'u-owner',
        );
    for (final x in [
      s('s1', 1, _d('2026-11-04'), 110.5, 4.31, 535, ''),
      s('s2', 2, _d('2026-11-04'), 110.5, 4.31, 535, 'خاتم', 'c2', 100),
      s('s3', 86400001, _d('2026-11-05'), 110, 5.10, 650, tx('طوق', 'طقم'), 'c1'),
      s('s4', 86400002, _d('2026-11-05'), 116.5, 5.20, 650, 'عقد'),
    ]) {
      salesT[x.id] = x;
    }
    if (showcase) _seedShowcaseSales(s);
    // Saudi sample: 22 karat first (most sold there).
    // Saudi sample: amounts shown in riyal (display only, data stays USD).
    if (showcase) settingsV = settingsV.copyWith(selKarat: 22).withDisplayCurrency(DisplayCurrency.sar);
    for (final p in [
      Purchase(id: 'p1', date: _d('2026-11-02'), karat: 21, price: 109.8, weight: 10, total: 109.8 * 10, createdAt: t0.subtract(const Duration(milliseconds: 200000000))),
      Purchase(id: 'p2', date: _d('2026-11-03'), karat: 24, price: 125.5, weight: 3, total: 125.5 * 3, createdAt: t0.subtract(const Duration(milliseconds: 100000000))),
      Purchase(id: 'p3', date: _d('2026-11-04'), karat: 21, price: 110.2, weight: 6.5, total: 110.2 * 6.5, createdAt: t0.add(const Duration(milliseconds: 5))),
    ]) {
      purchasesT[p.id] = p;
    }
    if (showcase) {
      // matching buys, so the month's weights and profit look like a real shop
      for (var day = 1; day <= 60; day++) {
        final w = 22.0 + (day * 7) % 9;
        final price = 104.0 + (day % 3);
        final date = _d(isoDate(DateTime.utc(2026, 11, 5).subtract(Duration(days: day))));
        purchasesT['y$day'] = Purchase(id: 'y$day', date: date, karat: 21, price: price, weight: w, total: price * w, createdAt: _dt(t0.subtract(Duration(days: day))));
      }
    }
    customersT['c1'] = Customer(id: 'c1', name: showcase ? 'أبو فهد' : 'أبو خالد', phone: showcase ? '0551234567' : '0933123456', createdAt: _dt(DateTime.utc(2026, 11, 1)));
    customersT['c2'] = Customer(id: 'c2', name: showcase ? 'أم عبدالله' : _neutral ? 'أم محمد' : 'أم سامر', phone: showcase ? '0559876543' : '0944765432', createdAt: _dt(DateTime.utc(2026, 11, 1, 0, 1)));
    for (final e in [
      Expense(id: 'e1', date: _d('2026-11-02'), category: 'كهرباء', amountUsd: 35, note: tx('فاتورة تشرين ١', 'فاتورة أكتوبر')),
      Expense(id: 'e2', date: _d('2026-11-03'), category: 'أخرى', amountUsd: 20, note: 'صيانة الميزان'),
      Expense(id: 'e3', date: _d('2026-11-04'), category: 'أخرى', amountUsd: 12, note: 'ضيافة'),
    ]) {
      expensesT[e.id] = e;
    }
    openingT.addAll({24: 25, 22: 0, 21: 150, 18: 40, 14: 0});
    for (final m in [
      Member(id: 'm0', email: showcase ? showcaseEmail : _neutral ? neutralSample.owner : 'abdulrahman@dardahab.com', role: Role.owner, userId: 'u-owner', displayName: _ownerName),
      Member(id: 'm1', email: showcase ? 'rami@demo.local' : _neutral ? neutralSample.sales : 'samer@dardahab.com', role: Role.sales, userId: 'u-samer', displayName: _salesName),
      Member(id: 'm2', email: _viewerEmail, role: Role.viewer, userId: 'u-layla', displayName: showcase ? 'هبة' : _neutral ? 'مشاهد التقارير' : 'ليلى'),
    ]) {
      membersT[m.id] = m;
    }
    ActivityEntry a(String when, String who, ActivityAction k, String what) =>
        ActivityEntry(id: newId(), at: _dt(DateTime.parse(when)), action: k, who: who, summary: what);
    activityT.addAll([
      a('2026-11-05 13:20', _ownerName, ActivityAction.add, tx('بيع: عقد · 5.20 غ · ${_seedMoney('650')}', 'بيع: عقد · 5.20 جم · ${_seedMoney('650')}')),
      a('2026-11-05 11:05', _salesName, ActivityAction.add, tx('بيع: طوق · 5.10 غ · ${_seedMoney('650')}', 'بيع: طقم · 5.10 جم · ${_seedMoney('650')}')),
      a('2026-11-04 17:42', _ownerName, ActivityAction.edit, tx('بيع: خاتم · ربط بالزبون ${showcase ? 'أم عبدالله' : _neutral ? 'أم محمد' : 'أم سامر'}', 'بيع: خاتم · ربط بالعميل ${showcase ? 'أم عبدالله' : _neutral ? 'أم محمد' : 'أم سامر'}')),
      a('2026-11-04 16:30', _salesName, ActivityAction.add, tx('بيع: خاتم · 4.31 غ · ${_seedMoney('535')}', 'بيع: خاتم · 4.31 جم · ${_seedMoney('535')}')),
      a('2026-11-04 12:10', _salesName, ActivityAction.add, tx('بيع: قطعة · 4.31 غ · ${_seedMoney('535')}', 'بيع: قطعة · 4.31 جم · ${_seedMoney('535')}')),
      a('2026-11-04 09:00', _ownerName, ActivityAction.add, tx('شراء: 6.50 غ عيار 21 · ${_seedMoney('110.20')}/غ', 'شراء: 6.50 جم عيار 21 · ${_seedMoney('110.20')}/جم')),
      a('2026-11-03 18:15', _ownerName, ActivityAction.delete, 'مصروف: أخرى · ${_seedMoney('8')}'),
      a('2026-11-03 10:02', _ownerName, ActivityAction.add, 'موظفة: $_viewerEmail (مشاهدة التقارير)'),
    ]);
    final now = clock.now();
    snapshotsT.add(
      PriceSnapshot(
        id: newId(),
        takenAt: DateTime(now.year, now.month, now.day, 10),
        source: PriceSourceKind.spToday,
        gold: demoGold,
      ),
    );
    snapshotsT.add(
      PriceSnapshot(
        id: newId(),
        takenAt: DateTime(now.year, now.month, now.day, 10, 2),
        source: PriceSourceKind.telegram,
        fx: demoFx,
      ),
    );
  }

  /// Showcase: about two sales a day over the last month (fixed pattern, so
  /// the reports look alive; dates follow [shiftDays]).
  void _seedShowcaseSales(Sale Function(String, int, String, double, double, double, String, [String?, double]) s) {
    final notes = ['خاتم', 'حلق', tx('طوق', 'طقم'), tx('سنسال', 'سلسلة'), tx('إسوارة', 'أسورة'), 'عقد', 'تعليقة', 'محبس'];
    final base = DateTime.utc(2026, 11, 5);
    for (var day = 1; day <= 60; day++) {
      final date = isoDate(base.subtract(Duration(days: day)));
      final n = 3 + (day * 7) % 4;
      for (var k = 0; k < n; k++) {
        final i = day * 7 + k;
        final w = 2.0 + ((i * 37) % 90) / 10;
        final price = 108.0 + (i * 13) % 9;
        final rec = (w * price).roundToDouble();
        salesT['x$i'] = s('x$i', -day * 86400000 + k * 3600000, _d(date), price, w, rec, notes[i % notes.length], i % 5 == 0 ? 'c${1 + i % 2}' : null);
      }
    }
  }

  static const demoGold = {
    24: KaratPrice(usdBuy: 118.50, usdSell: 120.50),
    22: KaratPrice(usdBuy: 106.00, usdSell: 108.00),
    21: KaratPrice(usdBuy: 103.00, usdSell: 105.00),
    18: KaratPrice(usdBuy: 88.00, usdSell: 90.00),
    14: KaratPrice(usdBuy: 67.00, usdSell: 69.00),
  };
  static const demoFx = FxRate(buy: 154.25, sell: 154.75);
}

int _bySaleDesc(Sale a, Sale b) {
  final d = b.date.compareTo(a.date);
  if (d != 0) return d;
  return (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0));
}

class _FakeSales implements SalesRepository {
  _FakeSales(this.b);
  final FakeBackend b;

  List<Sale> _visible() {
    final r = b.role;
    final today = b.clock.today();
    final uid = b.auth.current.user?.id;
    return b.salesT.values.where((s) {
      if (s.isDeleted || !b.inView(s.id)) return false;
      if (r == Role.sales) return s.createdBy == uid && (s.createdAt == null || isoDate(s.createdAt!.toLocal()) == today || s.date == today);
      return r != null;
    }).toList()
      ..sort(_bySaleDesc);
  }

  @override
  Stream<List<Sale>> watchSales({DateRange? range, String? customerId}) => b.hub.watch(
    () => _visible()
        .where((s) => (range == null || range.contains(s.date)) && (customerId == null || s.customerId == customerId))
        .toList(),
  );

  @override
  Stream<Sale?> watchSale(String id) => b.hub.watch(() => _visible().where((s) => s.id == id).firstOrNull);

  @override
  Future<Sale> add(Sale sale) async {
    b.require((r) => r.canAddSales);
    b.checkKarat(sale.karat, sale.id);
    final s = _put(sale);
    b.wrote('sales', 'sale', s.toJson());
    b.changed();
    return s;
  }

  @override
  Future<void> addAll(List<Sale> sales, {Purchase? oldGold}) async {
    b.require((r) => r.canAddSales);
    if (oldGold != null) b.require((r) => r.canManagePurchases);
    // Before anything is saved: the basket goes in whole or not at all.
    b.checkKarats([for (final s in sales) (s.karat, s.id)]);
    final saved = [for (final s in sales) _put(s)];
    final p = oldGold == null ? null : _FakePurchases(b)._put(oldGold);
    b.wrote('sales', 'records', {'sales': [for (final s in saved) s.toJson()], 'purchases': [if (p != null) p.toRow('')]});
    b.changed();
  }

  Sale _put(Sale sale) {
    final u = b.auth.current.user!;
    final s = Sale(
      id: sale.id,
      date: sale.date,
      karat: sale.karat,
      price: sale.price,
      weight: sale.weight,
      receivedUsd: sale.receivedUsd,
      fee: sale.fee,
      note: sale.note,
      customerId: sale.customerId,
      debtUsd: sale.debtUsd,
      payments: sale.payments,
      rate: sale.rate,
      exchangeId: sale.exchangeId,
      createdBy: u.id,
      createdByEmail: u.email,
      createdAt: b.clock.now(),
    );
    b.salesT[s.id] = s;
    b.log(ActivityAction.add, 'sales', s.id, NumMask.raw(() => tx('بيع: ${s.note.isEmpty ? 'قطعة' : s.note} · ${f2(s.weight)} غ · ${b._logMoney(s.receivedUsd)}', 'بيع: ${s.note.isEmpty ? 'قطعة' : s.note} · ${f2(s.weight)} جم · ${b._logMoney(s.receivedUsd)}')));
    return s;
  }

  @override
  Future<Sale> update(Sale sale) async {
    b.require((r) => r.canEditSales);
    if (!b.salesT.containsKey(sale.id)) throw DataException.notFound;
    if (b.salesT[sale.id]!.karat != sale.karat) b.checkKarat(sale.karat, sale.id);
    final s = sale.copyWith(updatedAt: b.clock.now());
    b.salesT[s.id] = s;
    b.wrote('sales', 'sale', s.toJson());
    b.log(ActivityAction.edit, 'sales', s.id, NumMask.raw(() => tx('بيع: ${s.note.isEmpty ? 'قطعة' : s.note} · ${f2(s.weight)} غ · ${b._logMoney(s.receivedUsd)}', 'بيع: ${s.note.isEmpty ? 'قطعة' : s.note} · ${f2(s.weight)} جم · ${b._logMoney(s.receivedUsd)}')));
    b.changed();
    return s;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canDeleteSales);
    final s = b.salesT[id];
    if (s == null) throw DataException.notFound;
    b.salesT[id] = s.copyWith(deletedAt: () => b.clock.now());
    b.wrote('sales', 'sale', b.salesT[id]!.toJson());
    b.log(ActivityAction.delete, 'sales', id, NumMask.raw(() => tx('بيع: ${s.note.isEmpty ? 'قطعة' : s.note} · ${f2(s.weight)} غ', 'بيع: ${s.note.isEmpty ? 'قطعة' : s.note} · ${f2(s.weight)} جم')));
    b.changed();
  }
}

class _FakePurchases implements PurchasesRepository {
  _FakePurchases(this.b);
  final FakeBackend b;

  @override
  Stream<List<Purchase>> watchPurchases({DateRange? range}) => b.hub.watch(() {
    if (b.role == null || b.role == Role.sales) return const <Purchase>[];
    return b.purchasesT.values.where((p) => p.deletedAt == null && b.inView(p.id) && (range == null || range.contains(p.date))).toList()
      ..sort((x, y) {
        final d = y.date.compareTo(x.date);
        return d != 0 ? d : (y.createdAt ?? DateTime(0)).compareTo(x.createdAt ?? DateTime(0));
      });
  });

  @override
  Future<Purchase> add(Purchase p) async {
    b.require((r) => r.canManagePurchases);
    final x = _put(p);
    b.wrote('purchases', 'upsert', x.toRow(''));
    b.changed();
    return x;
  }

  Purchase _put(Purchase p) {
    final x = Purchase(
      id: p.id,
      date: p.date,
      karat: p.karat,
      price: p.price,
      weight: p.weight,
      total: p.total,
      note: p.note,
      customerId: p.customerId,
      exchangeId: p.exchangeId,
      paidBy: p.paidBy,
      createdAt: b.clock.now(),
      createdBy: b.auth.current.user?.id,
    );
    b.purchasesT[x.id] = x;
    b.log(ActivityAction.add, 'purchases', x.id, NumMask.raw(() => tx('شراء: ${f2(x.weight)} غ عيار ${x.karat} · ${b._logMoney(x.price)}/غ', 'شراء: ${f2(x.weight)} جم عيار ${x.karat} · ${b._logMoney(x.price)}/جم')));
    return x;
  }

  @override
  Future<Purchase> update(Purchase p) async {
    b.require((r) => r.canManagePurchases);
    if (!b.purchasesT.containsKey(p.id)) throw DataException.notFound;
    b.purchasesT[p.id] = p;
    b.wrote('purchases', 'upsert', p.toRow(''));
    b.log(ActivityAction.edit, 'purchases', p.id, NumMask.raw(() => tx('شراء: ${f2(p.weight)} غ عيار ${p.karat} · ${b._logMoney(p.price)}/غ', 'شراء: ${f2(p.weight)} جم عيار ${p.karat} · ${b._logMoney(p.price)}/جم')));
    b.changed();
    return p;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canManagePurchases);
    final p = b.purchasesT[id];
    if (p == null) throw DataException.notFound;
    b.purchasesT[id] = p.copyWith(deletedAt: () => b.clock.now());
    b.wrote('purchases', 'upsert', b.purchasesT[id]!.toRow(''));
    b.log(ActivityAction.delete, 'purchases', id, NumMask.raw(() => tx('شراء: ${f2(p.weight)} غ عيار ${p.karat}', 'شراء: ${f2(p.weight)} جم عيار ${p.karat}')));
    b.changed();
  }
}

class _FakeCustomers implements CustomersRepository {
  _FakeCustomers(this.b);
  final FakeBackend b;

  List<Customer> _all() => b.role == null ? const [] : (b.customersT.values.where((c) => b.inView(c.id)).toList()..sort((x, y) => x.name.compareTo(y.name)));
  Iterable<Sale> _liveSales() => b.salesT.values.where((s) => s.counts);

  @override
  Stream<List<Customer>> watchCustomers() => b.hub.watch(_all);

  @override
  Stream<Customer?> watchCustomer(String id) => b.hub.watch(() => _all().where((c) => c.id == id).firstOrNull);

  @override
  Stream<List<CustomerBalance>> watchBalances() => b.hub.watch(() {
    final list = [
      for (final c in _all())
        CustomerBalance(
          customer: c,
          debtUsd: _liveSales().where((s) => s.customerId == c.id).fold(0.0, (a, s) => a + s.debtUsd) +
              b.customerDebtsT.values.where((d) => d.customerId == c.id).fold(0.0, (a, d) => a + d.amountUsd),
          paidUsd: b.debtPaymentsT.values.where((p) => p.customerId == c.id).fold(0.0, (a, p) => a + p.amountUsd),
          salesCount: _liveSales().where((s) => s.customerId == c.id).length,
        ),
    ];
    list.sort((x, y) {
      final d = y.balanceUsd.compareTo(x.balanceUsd);
      return d != 0 ? d : x.customer.name.compareTo(y.customer.name);
    });
    return list;
  });

  @override
  Stream<List<Debt>> watchDebts(String customerId) => b.hub.watch(() {
    if (b.role == null) return const <Debt>[];
    double paid(bool Function(DebtPayment) f) => b.debtPaymentsT.values.where(f).fold(0.0, (a, p) => a + p.amountUsd);
    final sales = _liveSales().where((s) => s.customerId == customerId && s.debtUsd > 0).toList()..sort(_bySaleDesc);
    final own = b.customerDebtsT.values.where((d) => d.customerId == customerId).toList()
      ..sort((x, y) => y.date.compareTo(x.date));
    final all = <Debt>[
      for (final s in sales) Debt(sale: s, paidUsd: paid((p) => p.saleId == s.id)),
      for (final d in own) Debt(standalone: d, paidUsd: paid((p) => p.debtId == d.id)),
    ]..sort((x, y) => y.date.compareTo(x.date));
    return all;
  });

  @override
  Stream<List<DebtPayment>> watchDebtPayments(String customerId) => b.hub.watch(
    () => b.role == null
        ? const <DebtPayment>[]
        : (b.debtPaymentsT.values.where((p) => p.customerId == customerId).toList()..sort((x, y) => y.paidAt.compareTo(x.paidAt))),
  );

  @override
  Stream<List<DebtPayment>> watchAllDebtPayments({DateRange? range}) => b.hub.watch(() {
    if (b.role == null) return const <DebtPayment>[];
    return (b.debtPaymentsT.values.where((p) => b.inView(p.customerId) && (range == null || range.contains(isoDate(p.paidAt.toLocal())))).toList()
      ..sort((x, y) => y.paidAt.compareTo(x.paidAt)));
  });

  @override
  Future<CustomerDebt> addDebt(CustomerDebt d) async {
    b.require((r) => r.canRecordDebtPayments);
    b.requireOpen(Features.customers);
    if (!b.customersT.containsKey(d.customerId)) throw DataException.notFound;
    final x = CustomerDebt(id: d.id, customerId: d.customerId, date: d.date, amountUsd: d.amountUsd, note: d.note, createdAt: b.clock.now());
    b.customerDebtsT[x.id] = x;
    b.wrote('customer_debts', 'upsert', x.toRow(''));
    b.log(ActivityAction.add, 'customer_debts', x.id, tx('دين: ${b.showcase ? b._logMoney(x.amountUsd) : '${x.amountUsd} \$'}', 'مستحق: ${b.showcase ? b._logMoney(x.amountUsd) : '${x.amountUsd} \$'}'));
    b.changed();
    return x;
  }

  @override
  Future<void> deleteDebt(String id) async {
    b.require((r) => r.canRecordDebtPayments);
    b.requireOpen(Features.customers);
    if (b.customerDebtsT.remove(id) == null) throw DataException.notFound;
    b.wrote('customer_debts', 'delete', {'id': id});
    b.log(ActivityAction.delete, 'customer_debts', id, tx('دين', 'مستحق'));
    b.changed();
  }

  @override
  Future<Customer> add(Customer c) async {
    b.require((r) => r.canAddCustomers);
    b.requireOpen(Features.customers);
    final x = Customer(id: c.id, name: c.name, phone: c.phone, notes: c.notes, createdAt: b.clock.now());
    b.customersT[x.id] = x;
    b.wrote('customers', 'upsert', x.toRow(''));
    b.log(ActivityAction.add, 'customers', x.id, tx('زبون: ${x.name}', 'عميل: ${x.name}'));
    b.changed();
    return x;
  }

  @override
  Future<Customer> update(Customer c) async {
    b.require((r) => r.canEditCustomers);
    b.requireOpen(Features.customers);
    if (!b.customersT.containsKey(c.id)) throw DataException.notFound;
    b.customersT[c.id] = c;
    b.wrote('customers', 'upsert', c.toRow(''));
    b.log(ActivityAction.edit, 'customers', c.id, tx('زبون: ${c.name}', 'عميل: ${c.name}'));
    b.changed();
    return c;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canEditCustomers);
    b.requireOpen(Features.customers);
    final c = b.customersT.remove(id);
    b.wrote('customers', 'delete', {'id': id});
    if (c == null) throw DataException.notFound;
    b.log(ActivityAction.delete, 'customers', id, tx('زبون: ${c.name}', 'عميل: ${c.name}'));
    b.changed();
  }

  @override
  Future<void> deleteWithRecords(String id) async {
    b.require((r) => r.canEditCustomers);
    b.requireOpen(Features.customers);
    final c = b.customersT[id];
    if (c == null) throw DataException.notFound;
    // Children first (foreign keys): the order an older server needs.
    final children = <Map<String, Object?>>[];
    void gone(String table, String id) => children.add({'table': table, 'id': id});
    final saleIds = {for (final s in b.salesT.values) if (s.customerId == id) s.id};
    for (final p in b.debtPaymentsT.values.where((p) => p.customerId == id || saleIds.contains(p.saleId)).toList()) {
      b.debtPaymentsT.remove(p.id);
      gone('debt_payments', p.id);
    }
    for (final d in b.customerDebtsT.values.where((d) => d.customerId == id).toList()) {
      b.customerDebtsT.remove(d.id);
      gone('customer_debts', d.id);
    }
    for (final sid in saleIds) {
      b.salesT.remove(sid);
      gone('sales', sid);
    }
    for (final p in b.purchasesT.values.where((p) => p.customerId == id).toList()) {
      b.purchasesT.remove(p.id);
      gone('purchases', p.id);
    }
    b.customersT.remove(id);
    b.wrote('customers', 'customer_delete', {'id': id, 'children': children});
    b.log(ActivityAction.delete, 'customers', id, tx('زبون مع كل سجلاته: ${c.name}', 'عميل مع جميع سجلاته: ${c.name}'));
    b.changed();
  }

  @override
  Future<DebtPayment> addDebtPayment(DebtPayment p) async {
    b.require((r) => r.canRecordDebtPayments);
    b.requireOpen(Features.customers);
    b.debtPaymentsT[p.id] = p;
    b.wrote('debt_payments', 'upsert', p.toRow(''));
    b.changed();
    return p;
  }

  @override
  Future<void> deleteDebtPayment(String id) async {
    b.require((r) => r.canRecordDebtPayments);
    b.requireOpen(Features.customers);
    b.debtPaymentsT.remove(id);
    b.wrote('debt_payments', 'delete', {'id': id});
    b.changed();
  }
}

class _FakeExpenses implements ExpensesRepository {
  _FakeExpenses(this.b);
  final FakeBackend b;

  @override
  Stream<List<Expense>> watchExpenses({DateRange? range}) => b.hub.watch(() {
    if (b.role == null || b.role == Role.sales) return const <Expense>[];
    return b.expensesT.values.where((e) => b.inView(e.id) && (range == null || range.contains(e.date))).toList()
      ..sort((x, y) => y.date.compareTo(x.date));
  });

  @override
  Future<Expense> add(Expense e) async {
    b.require((r) => r.canManageExpenses);
    b.requireOpen(Features.expenses);
    b.expensesT[e.id] = e;
    b.wrote('expenses', 'upsert', e.toRow(''));
    b.log(ActivityAction.add, 'expenses', e.id, NumMask.raw(() => 'مصروف: ${e.category} · ${b._logMoney(e.amountUsd)}'));
    b.changed();
    return e;
  }

  @override
  Future<Expense> update(Expense e) async {
    b.require((r) => r.canManageExpenses);
    b.requireOpen(Features.expenses);
    b.expensesT[e.id] = e;
    b.wrote('expenses', 'upsert', e.toRow(''));
    b.log(ActivityAction.edit, 'expenses', e.id, NumMask.raw(() => 'مصروف: ${e.category} · ${b._logMoney(e.amountUsd)}'));
    b.changed();
    return e;
  }

  @override
  Future<void> delete(String id) async {
    b.require((r) => r.canManageExpenses);
    b.requireOpen(Features.expenses);
    final e = b.expensesT.remove(id);
    b.wrote('expenses', 'delete', {'id': id});
    if (e != null) b.log(ActivityAction.delete, 'expenses', id, NumMask.raw(() => 'مصروف: ${e.category} · ${b._logMoney(e.amountUsd)}'));
    b.changed();
  }
}

class _FakeCashCloses implements CashClosesRepository {
  _FakeCashCloses(this.b);
  final FakeBackend b;

  List<CashClose> _all() => b.role == null || b.role == Role.sales
      ? const []
      : (b.closesT.values.where((c) => b.inView(c.id)).toList()..sort((x, y) => (y.createdAt ?? DateTime(0)).compareTo(x.createdAt ?? DateTime(0))));

  @override
  Stream<List<CashClose>> watchCloses({DateRange? range}) =>
      b.hub.watch(() => _all().where((c) => range == null || range.contains(c.date)).toList());

  @override
  Stream<CashClose?> watchForDate(String date) => b.hub.watch(() => _all().where((c) => c.date == date).firstOrNull);

  @override
  Future<CashClose> add(CashClose c) async {
    b.require((r) => r.canCloseCash);
    b.requireOpen(Features.cashbox);
    final x = CashClose(id: c.id, date: c.date, expected: c.expected, counted: c.counted, note: c.note, closedBy: b.auth.current.user?.id, createdAt: b.clock.now());
    b.closesT[x.id] = x;
    b.wrote('cash_closes', 'upsert', x.toRow('')..remove('closed_by'));
    b.changed();
    return x;
  }
}

class _FakeStock implements StockRepository {
  _FakeStock(this.b);
  final FakeBackend b;

  @override
  Stream<Map<int, double>> watchOpening() => b.hub.watch(() => Map.unmodifiable(b.branches?.opening ?? b.openingT));

  @override
  Future<void> setOpening(int karat, double grams) async {
    b.require((r) => r.canEditStock);
    final br = b.branches;
    if (br != null && br.active && br.view == null) throw const DataException('branch', 'اختر الفرع أولاً');
    final opening = br?.view == null ? b.openingT : br!.openingOf(br.view!);
    final at = br?.view;
    if (at != null) br!.openingChanged(at, karat, opening[karat] ?? 0, grams);
    opening[karat] = grams;
    if (at == null || at == br!.main) b.wrote('stock_opening', 'upsert_pk', {'karat': karat, 'grams': grams});
    b.changed();
  }
}

class _FakeMembers implements MembersRepository {
  _FakeMembers(this.b);
  final FakeBackend b;

  @override
  Stream<List<Member>> watchMembers() => b.hub.watch(() {
    final r = b.role;
    if (r == null) return const <Member>[];
    final all = b.membersT.values.where((m) => !b.hiddenMember(m)).toList()..sort((x, y) => x.role.index.compareTo(y.role.index));
    return r.isAdmin ? all : all.where((m) => m.userId == b.auth.current.user?.id).toList();
  });

  @override
  Future<Member> invite({required String email, required Role role, String displayName = '', String? accessUntil}) async {
    b.require((r) => r.canManageMembers);
    final e = email.trim().toLowerCase();
    if (b.membersT.values.any((m) => m.email.toLowerCase() == e)) {
      throw DataException('conflict', tx('هذا البريد مضاف من قبل', 'هذا البريد الإلكتروني مضاف مسبقاً'));
    }
    if (role == Role.owner) throw DataException.permission; // owner comes from the developer only
    if (b.developerEmails.contains(e)) throw DataException('reserved', tx('هذا البريد محجوز', 'هذا البريد الإلكتروني محجوز'));
    final m = Member(id: newId(), email: e, role: role, displayName: displayName, createdAt: b.clock.now(), accessUntil: accessUntil);
    b.membersT[m.id] = m;
    b.wrote('members', 'upsert', {'id': m.id, 'email': m.email, 'role': m.role.key, 'access_until': accessUntil});
    b.log(ActivityAction.add, 'members', m.id, 'عضو: ${m.email} (${role.labelAr})');
    b.changed();
    return m;
  }

  /// `members_guard_developer`: only the developer touches his own row.
  void _guardDeveloper(Member old) {
    final dev = b.auth.current.user?.isDeveloper ?? false;
    if (b.developerEmails.contains(old.email.trim().toLowerCase()) && !dev) throw DataException.permission;
  }

  void _guardLastOwner(Member old, {Member? next}) {
    final stillOwner = next != null && next.role == Role.owner && next.active;
    if (old.role == Role.owner && old.active && !stillOwner &&
        !b.membersT.values.any((m) => m.id != old.id && m.role == Role.owner && m.active)) {
      throw DataException('last_owner', tx('يجب أن يبقى مالك واحد على الأقل', 'يجب أن يبقى مالك واحد على الأقل'));
    }
  }

  @override
  Future<Member> update(Member m) async {
    b.require((r) => r.canManageMembers);
    final old = b.membersT[m.id];
    if (old == null) throw DataException.notFound;
    _guardDeveloper(old);
    if (m.role == Role.owner && old.role != Role.owner) throw DataException.permission;
    if (m.role == Role.owner && m.accessUntil != null) throw DataException.permission;
    if (old.blockedByDeveloper && m.blockedByDeveloper != old.blockedByDeveloper) throw DataException.permission;
    _guardLastOwner(old, next: m);
    b.membersT[m.id] = m;
    b.wrote('members', 'upsert', {'id': m.id, 'email': m.email, 'role': m.role.key, 'active': m.active, 'access_until': m.accessUntil});
    b.log(ActivityAction.edit, 'members', m.id, 'عضو: ${m.email} (${m.role.labelAr})');
    b.changed();
    return m;
  }

  @override
  Future<void> remove(String memberId) async {
    b.require((r) => r.canManageMembers);
    final old = b.membersT[memberId];
    if (old == null) throw DataException.notFound;
    _guardDeveloper(old);
    _guardLastOwner(old);
    b.membersT.remove(memberId);
    b.wrote('members', 'delete', {'id': memberId});
    b.log(ActivityAction.delete, 'members', memberId, 'عضو: ${old.email}');
    b.changed();
  }
}

class _FakeActivity implements ActivityRepository {
  _FakeActivity(this.b);
  final FakeBackend b;

  @override
  Stream<List<ActivityEntry>> watchActivity({int limit = 200}) =>
      b.hub.watch(() => (b.role?.canSeeActivity ?? false) ? b.activityT.take(limit).toList() : const <ActivityEntry>[]);

  @override
  Future<void> log(ActivityAction action) async {
    final u = b.auth.current.user;
    if (u == null) return;
    b.activityT.insert(0, ActivityEntry(id: newId(), at: b.clock.now(), action: action, userId: u.id, email: u.email, who: u.displayName, summary: action.labelAr));
    b.changed();
  }
}

class _FakeSettings implements SettingsRepository {
  _FakeSettings(this.b);
  final FakeBackend b;

  @override
  ShopSettings get current => b.settingsV;

  @override
  Stream<ShopSettings> watchSettings() => b.hub.watch(() => b.settingsV);

  @override
  Future<void> save(ShopSettings s) async {
    b.require((r) => r.canEditSettings);
    b.settingsV = s;
    b.wrote('shop_settings', 'settings', s.toKv());
    b.changed();
  }
}

class _FakeSnapshots implements PriceSnapshotsRepository {
  _FakeSnapshots(this.b);
  final FakeBackend b;

  @override
  Stream<({PriceSnapshot? gold, PriceSnapshot? fx})> watchLatest() => b.hub.watch(() {
    // Only prices of the market of now (REFERENCE §74).
    final sorted = b.snapshotsT.where((s) => (!HomeShop.saudi || AppMarket.takes(s.source.key))).toList()..sort((x, y) => y.takenAt.compareTo(x.takenAt));
    return (gold: sorted.where((s) => s.gold.isNotEmpty).firstOrNull, fx: sorted.where((s) => s.fx != null).firstOrNull);
  });

  @override
  Stream<List<PriceSnapshot>> watchHistory({int limit = 50}) =>
      b.hub.watch(() => (b.snapshotsT.where((s) => (!HomeShop.saudi || AppMarket.takes(s.source.key))).toList()..sort((x, y) => y.takenAt.compareTo(x.takenAt))).take(limit).toList());

  @override
  Future<PriceSnapshot?> lastGoldBefore(DateTime t) async {
    final older = b.goldBefore;
    if (older != null) return older(t);
    return (b.snapshotsT.where((s) => s.gold.isNotEmpty && s.takenAt.isBefore(t) && (!HomeShop.saudi || AppMarket.takes(s.source.key))).toList()..sort((x, y) => y.takenAt.compareTo(x.takenAt))).firstOrNull;
  }

  @override
  Future<void> add(PriceSnapshot s) async {
    b.ensureWritable();
    b.snapshotsT.add(s);
    b.wrote('price_snapshots', 'upsert', s.toRow(''));
    b.changed();
  }
}

class FakeAuthService implements AuthService {
  FakeAuthService(this.b);
  final FakeBackend b;
  AuthState _state = const AuthState.signedOut();
  final _ctl = StreamController<AuthState>.broadcast(sync: true);

  @override
  AuthState get current => _state;

  @override
  Stream<AuthState> watch() async* {
    yield _state;
    yield* _ctl.stream;
  }

  void _set(AuthState s) {
    _state = s;
    _ctl.add(s);
    b.changed();
  }

  /// Used by the real auth service to publish its state.
  void publish(AuthState s) => _set(s);

  AppUser _userOf(Member m) =>
      AppUser(id: m.userId ?? 'u-${m.id}', email: m.email, role: m.role, name: m.displayName, memberId: m.id);

  /// Tests / demo: sign straight in as the first member with [role].
  AppUser signInAs(Role role) {
    final m = b.membersT.values.firstWhere((m) => m.role == role, orElse: () => Member(id: 'm-$role', email: '${role.key}@demo.local', role: role, userId: 'u-${role.key}'));
    final u = _userOf(m);
    _set(AuthState(AuthStatus.signedIn, user: u));
    return u;
  }

  /// Tests / demo: sign in as the developer (لوحة المطوّر only).
  AppUser signInAsDeveloper([String email = 'dev@dardahab.local']) {
    final u = AppUser(id: 'u-dev', email: email, role: Role.viewer, isDeveloper: true);
    _set(AuthState(AuthStatus.developer, user: u));
    return u;
  }

  @override
  Future<AppUser> signInWithEmail(String email, String password) async {
    final e = email.trim().toLowerCase();
    if (password.isEmpty) throw const AuthException(AuthErrorKind.wrongPassword);
    if (b.developerEmails.contains(e)) {
      recordFakeAuthEvent(b, e, 'email', AuthOutcome.success, developer: true);
      return signInAsDeveloper(e);
    }
    final blocked = b.membersT.values.where((m) => m.email.toLowerCase() == e && m.blockedByDeveloper).firstOrNull;
    if (blocked != null) {
      recordFakeAuthEvent(b, e, 'email', AuthOutcome.blocked);
      _set(AuthState(AuthStatus.blocked, email: e, reason: blocked.blockedReason));
      throw const AuthException(AuthErrorKind.blocked);
    }
    final m = b.membersT.values.where((m) => m.email.toLowerCase() == e && m.active).firstOrNull;
    if (m == null) {
      recordFakeAuthEvent(b, e, 'email', AuthOutcome.notMember);
      if (!b.accounts.contains(e)) throw const AuthException(AuthErrorKind.unknownEmail);
      _set(_pendingState(e));
      throw const AuthException(AuthErrorKind.pendingApproval);
    }
    if (m.expiredOn(b.clock.today())) {
      recordFakeAuthEvent(b, e, 'email', AuthOutcome.notMember, detail: 'access_expired');
      _set(AuthState(AuthStatus.expired, email: e));
      throw const AuthException(AuthErrorKind.expired);
    }
    recordFakeAuthEvent(b, e, 'email', AuthOutcome.success);
    final u = _userOf(m);
    _set(AuthState(AuthStatus.signedIn, user: u));
    await b.activity.log(ActivityAction.login);
    return u;
  }

  @override
  Future<AppUser> signInWithGoogle() async => signInAs(Role.owner);

  /// «بانتظار الموافقة» state of an account without a shop.
  AuthState _pendingState(String email) {
    final uid = fakeUserId(email);
    final req = b.invites.open.where((x) => x.userId == uid).isNotEmpty;
    final ownerRejected = b.invites.rejectedBy[uid];
    return AuthState(
      AuthStatus.notMember,
      email: email,
      joinShop: req ? b.admin.shopName : ownerRejected,
      joinRejected: !req && ownerRejected != null,
      rejected: !req && ownerRejected == null && b.admin.rejected.contains(uid),
    );
  }

  /// Re-publishes the «بانتظار الموافقة» state (after a code was used).
  void refreshPending() {
    if (_state.status == AuthStatus.notMember && _state.email != null) _set(_pendingState(_state.email!));
  }

  /// Demo accounts have no second code.
  @override
  Future<void> verifyCode(String code) async {}

  @override
  Future<void> recheck() async {
    final e = _state.email;
    if (_state.status != AuthStatus.notMember || e == null) return;
    final m = b.membersT.values.where((m) => m.email.toLowerCase() == e && m.active).firstOrNull;
    if (m == null) {
      _set(_pendingState(e));
      return;
    }
    _set(AuthState(AuthStatus.signedIn, user: _userOf(m)));
  }

  /// Demo: the account exists right away (the e-mail counts as confirmed) and
  /// shows up in the developer's pending list.
  @override
  Future<bool> signUpWithEmail(String email, String password) async {
    final e = email.trim().toLowerCase();
    if (b.accounts.add(e) && !b.membersT.values.any((m) => m.email.toLowerCase() == e)) {
      b.admin.pending.add(PendingUser(id: fakeUserId(e), email: e, createdAt: b.clock.now(), confirmed: true));
    }
    return true;
  }

  @override
  Future<void> resetPassword(String email) async {}

  @override
  Future<void> changePassword(String newPassword) async {}

  @override
  Future<void> changeEmail(String newEmail) async {}

  @override
  Future<void> signOut() async {
    await b.activity.log(ActivityAction.logout);
    _set(const AuthState.signedOut());
  }
}

class FakePricesService implements PricesService {
  FakePricesService(this.b)
    : _state = PricesState(
        gold: FakeBackend.demoGold,
        fx: FakeBackend.demoFx,
        goldUpdatedAt: DateTime(b.clock.now().year, b.clock.now().month, b.clock.now().day, 10),
        fxUpdatedAt: DateTime(b.clock.now().year, b.clock.now().month, b.clock.now().day, 10, 2),
        goldStatus: SourceStatus.ok,
        fxStatus: SourceStatus.ok,
      );
  final FakeBackend b;
  PricesState _state;
  final _hub = ChangeHub();

  /// Set by tests to simulate a source failure on the next [refresh].
  SourceStatus? nextGoldStatus;
  SourceStatus? nextFxStatus;

  @override
  PricesState get current => _state.copyWith(convSide: b.settingsV.convSide);

  @override
  Stream<PricesState> watch() => _hub.watch(() => current);

  void _set(PricesState s) {
    _state = s;
    _hub.notify();
  }

  @override
  Future<void> refresh() async {
    if (!b.features.isOpen(Features.autoPrices)) return; // plan: typed by hand
    _set(_state.copyWith(goldStatus: SourceStatus.loading, fxStatus: SourceStatus.loading));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final now = b.clock.now();
    final g = nextGoldStatus ?? SourceStatus.ok, f = nextFxStatus ?? SourceStatus.ok;
    _set(
      _state.copyWith(
        goldStatus: g,
        fxStatus: f,
        goldUpdatedAt: g == SourceStatus.ok ? () => now : null,
        fxUpdatedAt: f == SourceStatus.ok ? () => now : null,
      ),
    );
  }

  @override
  void marketChanged() {}

  @override
  Future<void> setManual({Map<int, KaratPrice>? gold, FxRate? fx}) async {
    b.require((r) => r.canEditPrices);
    final now = b.clock.now();
    _set(
      _state.copyWith(
        gold: gold != null ? {..._state.gold, ...gold} : null,
        fx: fx != null ? () => fx : null,
        manualGold: gold != null ? true : null,
        manualFx: fx != null ? true : null,
        goldUpdatedAt: gold != null ? () => now : null,
        fxUpdatedAt: fx != null ? () => now : null,
      ),
    );
  }

  @override
  Future<void> clearManual() async {
    _set(_state.copyWith(gold: FakeBackend.demoGold, fx: () => FakeBackend.demoFx, manualGold: false, manualFx: false));
  }
}

class FakeSyncService implements SyncService {
  SyncState _s = const SyncState();
  final _hub = ChangeHub();

  @override
  Stream<String> get notices => const Stream.empty();
  @override
  SyncState get current => _s;

  @override
  Stream<SyncState> watch() => _hub.watch(() => _s);

  /// Demo: show «N عمليات ناطرة النت».
  void simulate(SyncState s) {
    _s = s;
    _hub.notify();
  }

  @override
  Future<void> syncNow() async => simulate(_s.copyWith(pending: 0, online: true, lastSyncedAt: DateTime.now()));
}

class FakeFreeVersionService implements FreeVersionService {
  FakeFreeVersionService(this.clock, {this.paid = false});
  final AppClock clock;

  /// Showcase: a paid copy (no «مجانية · باقي» chip).
  final bool paid;
  late final DateTime _exp = clock.now().add(const Duration(days: 4, hours: 21, minutes: 12));

  @override
  bool get supported => true;

  @override
  Future<FreeExpiry?> expiry() async => paid ? null : FreeExpiry(expiresAt: _exp, now: clock.now());

  @override
  Future<bool> renew() async => true;
}

/// Server space in the demo: [usedBytes] of a 500 MB plan (set it to preview
/// the 80 % / 90 % alerts). Owner or developer only, like the server.
class FakeStorageService implements StorageService {
  FakeStorageService(this.b);
  final FakeBackend b;
  int usedBytes = 30 * 1024 * 1024;
  int limitBytes = 500 * 1024 * 1024;
  int logsBytes = 2 * 1024 * 1024;

  void _check() {
    final u = b.auth.current.user;
    if (u == null || !(u.isDeveloper || u.role == Role.owner)) throw DataException.permission;
  }

  @override
  Future<StorageStatus> status() async {
    _check();
    return StorageStatus(
      usedBytes: usedBytes,
      limitBytes: limitBytes,
      pct: (100 * usedBytes / limitBytes * 10).round() / 10,
      dbBytes: usedBytes ~/ 2,
      logsBytes: logsBytes,
      dataBytes: 1600 * 1024,
      oldestLogAt: b.snapshotsT.isEmpty ? null : b.snapshotsT.map((s) => s.takenAt).reduce((a, c) => a.isBefore(c) ? a : c),
    );
  }

  @override
  Future<int> prune({required int keepDays}) async {
    _check();
    if (keepDays < storageMinKeepDays) throw DataException('validation', tx('يجب أن تبقى آخر 30 يوماً على الأقل', 'يجب الاحتفاظ بآخر 30 يوماً على الأقل'));
    final cut = b.clock.now().subtract(Duration(days: keepDays));
    final before = b.snapshotsT.length + b.activityT.length;
    b.snapshotsT.removeWhere((s) => s.takenAt.isBefore(cut));
    b.activityT.removeWhere((a) => a.at.isBefore(cut));
    usedBytes = (usedBytes - logsBytes ~/ 2).clamp(0, limitBytes);
    logsBytes ~/= 2;
    b.changed();
    return before - b.snapshotsT.length - b.activityT.length;
  }

  @override
  Future<int> reset() async {
    _check();
    // v202: on the Saudi base only the developer resets (Dar Dahab: the owner too).
    if (HomeShop.saudi && !(b.auth.current.user?.isDeveloper ?? false)) throw DataException.permission;
    final n = b.salesT.length + b.purchasesT.length + b.customersT.length + b.debtPaymentsT.length +
        b.customerDebtsT.length + b.expensesT.length + b.closesT.length + b.snapshotsT.length + b.activityT.length;
    b.salesT.clear();
    b.purchasesT.clear();
    b.customersT.clear();
    b.debtPaymentsT.clear();
    b.customerDebtsT.clear();
    b.expensesT.clear();
    b.closesT.clear();
    b.openingT.updateAll((_, _) => 0);
    b.snapshotsT.clear();
    b.activityT.clear();
    usedBytes = 15 * 1024 * 1024;
    logsBytes = 0;
    b.changed();
    return n;
  }
}



/// «راسل الدعم» in the demo: the developer answers once after each message.
class FakeSupportChat implements SupportChatService {
  FakeSupportChat(this.b);
  final FakeBackend b;
  final List<SupportMessage> messages = [];

  void _check() {
    final u = b.auth.current.user;
    if (u == null || u.isDeveloper || u.role != Role.owner) throw DataException.permission;
  }

  @override
  Future<List<SupportMessage>> thread() async {
    _check();
    return List.unmodifiable(messages);
  }

  @override
  VoiceRecorder? get recorder => _recorder;
  late final _recorder = FakeVoiceRecorder(b);

  /// «قاعدة البيانات» closed the conversation: everything is removed.
  void close() => messages.clear();

  @override
  bool get replies => true;

  @override
  Future<SupportPeek?> peek() async => null;

  @override
  Future<void> send(String body, {SupportMedia? media, String? replyTo}) async {
    _check();
    final t = body.trim();
    if ((t.isEmpty && media == null) || t.length > supportMaxLength) throw DataException('invalid', tx('الرسالة فارغة أو طويلة جداً', 'الرسالة فارغة أو طويلة جداً'));
    final now = b.clock.now();
    messages
      ..add(SupportMessage(id: 'm${messages.length}', body: t, fromDeveloper: false, at: now, media: media, replyTo: replyTo))
      ..add(SupportMessage(id: 'm${messages.length + 1}', body: tx('وصلت رسالتك، وسنرد عليك في أقرب وقت.', 'وصلت رسالتك، وسنرد عليك في أقرب وقت.'), fromDeveloper: true, at: now));
  }
}

/// «الدعم الفني» as a session in the demo. The developer accepts after
/// [acceptAfter] looks while a request waits (null = only through [accept]).
class FakeSupportSessions implements SupportSessionService {
  FakeSupportSessions(this.b);
  final FakeBackend b;
  SupportSession _s = const SupportSession();
  int _looks = 0;
  int? acceptAfter = 2;

  SupportSession get current => _s;

  void _check() {
    final u = b.auth.current.user;
    if (u == null || u.isDeveloper) throw DataException.permission;
  }

  @override
  Future<SupportSession> state() async {
    _check();
    if (_s.status == SupportSessionStatus.pending && acceptAfter != null && ++_looks >= acceptAfter!) accept();
    return _s;
  }

  @override
  Future<SupportSession> request(String subject) async {
    _check();
    if (_s.status case SupportSessionStatus.pending || SupportSessionStatus.active) return _s;
    final t = subject.trim();
    _looks = 0;
    return _s = SupportSession(status: SupportSessionStatus.pending, id: 's${b.clock.now().microsecondsSinceEpoch}', subject: t.isEmpty ? null : t, requestedAt: b.clock.now());
  }

  @override
  Future<SupportSession> cancel() async {
    _check();
    if (_s.status == SupportSessionStatus.pending) _s = const SupportSession();
    return _s;
  }

  @override
  Future<SupportSession> seen() async {
    _check();
    if (_s.status case SupportSessionStatus.ended || SupportSessionStatus.unavailable) _s = const SupportSession();
    return _s;
  }

  /// «قاعدة البيانات» pressed «قبول» (or opened one himself).
  void accept() => _s = SupportSession(status: SupportSessionStatus.active, id: _s.id ?? 'dev', subject: _s.subject, requestedAt: _s.requestedAt, acceptedAt: b.clock.now());

  /// «إنهاء المحادثة»: the conversation goes with it.
  void end() {
    _s = SupportSession(status: SupportSessionStatus.ended, id: _s.id);
    b.supportChat.close();
  }

  /// Nobody accepted in time.
  void expire() => _s = SupportSession(status: SupportSessionStatus.unavailable, id: _s.id);
}

/// Demo / tests: «records» silence for as long as the button was on.
class FakeVoiceRecorder implements VoiceRecorder {
  FakeVoiceRecorder(this.b);
  final FakeBackend b;
  DateTime? _from;

  @override
  Future<void> start() async => _from = b.clock.now();

  /// A made-up voice.
  static double _sound(int i) => (.35 + .3 * math.sin(i * .9) + .3 * math.sin(i * .37)).clamp(.05, 1);

  @override
  Stream<double> get levels => Stream.periodic(const Duration(milliseconds: 90), _sound);

  @override
  Future<SupportMedia> stop() async {
    final d = b.clock.now().difference(_from ?? b.clock.now());
    _from = null;
    return SupportMedia.voice(Uint8List(0), d < const Duration(seconds: 1) ? const Duration(seconds: 1) : d, wave: waveOf([for (var i = 0; i < waveBars; i++) _sound(i)]));
  }

  @override
  Future<void> cancel() async => _from = null;
}

/// Demo / tests: notifications are «not asked yet» until [enable].
class FakePush implements PushService {
  @override
  String permission = 'default';
  @override
  Future<bool> enable() async {
    permission = 'granted';
    return true;
  }
}
