import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'avatar/avatar_store.dart';
import 'backup/device_backup.dart';
import 'backup/shop_restore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'contracts.dart';
import 'storage/storage.dart';
import 'support_chat/support_chat.dart';
import 'support_chat/support_session.dart';
import 'devices/device_help.dart';
import 'support_consent/support_consent.dart';
import 'push/push_service.dart';
import 'fake/fake_backend.dart';
import 'chat/chat.dart';
import 'day_summary/day_summary.dart';
import 'chat/translator.dart';
import 'fake/fake_branches.dart';
import 'pieces/piece_photos.dart';
import 'sync/feature_store.dart';
import 'sync/seasonal_theme_store.dart';
import 'sync/whats_new_store.dart';
import 'sync/write_lock.dart';

/// Every repository/service of one backend (fake or Supabase).
class DataBackend {
  const DataBackend({
    required this.clock,
    required this.auth,
    required this.sales,
    required this.purchases,
    required this.customers,
    required this.expenses,
    required this.cashCloses,
    required this.stock,
    required this.members,
    required this.activity,
    required this.settings,
    required this.priceSnapshots,
    required this.prices,
    required this.sync,
    required this.freeVersion,
    required this.license,
    required this.admin,
    required this.invites,
    required this.scrap,
    required this.workshops,
    required this.orders,
    this.pieces,
    this.piecePhotos,
    this.avatars,
    this.drafts,
    this.diamond,
    this.branches,
    this.writeLock,
    this.seasonalTheme,
    this.supportAccess,
    this.features,
    this.whatsNew,
    this.storage,
    this.supportChat,
    this.supportSessions,
    this.deviceHelp,
    this.translator,
    this.chat,
    this.daySummary,
    this.devices,
    this.supportConsent,
    this.push,
    this.deviceBackup,
    this.restore,
    this.developerEmails = const {},
    this.demo = false,
  });

  factory DataBackend.fake(FakeBackend f, {PricesService? prices}) => DataBackend(
    clock: f.clock,
    auth: f.auth,
    sales: f.sales,
    purchases: f.purchases,
    customers: f.customers,
    expenses: f.expenses,
    cashCloses: f.cashCloses,
    stock: f.stock,
    members: f.members,
    activity: f.activity,
    settings: f.settings,
    priceSnapshots: f.priceSnapshots,
    prices: prices ?? f.prices,
    sync: f.sync,
    freeVersion: f.freeVersion,
    license: f.license,
    admin: f.admin,
    invites: f.invites,
    scrap: f.scrap,
    workshops: f.workshops,
    orders: f.orders,
    pieces: f.showcase || HomeShop.saudi ? f.pieces : null,
    piecePhotos: f.pieces.photos,
    avatars: f.avatars,
    drafts: f.showcase ? null : f.drafts,
    diamond: f.diamond,
    branches: f.branches,
    writeLock: f.writeLock,
    seasonalTheme: f.seasonalTheme,
    supportAccess: f.support,
    features: f.features,
    whatsNew: f.whatsNew,
    storage: f.storage,
    supportChat: f.supportChat,
    supportSessions: f.supportSessions,
    deviceHelp: HomeShop.saudi ? f.deviceHelp : null,
    chat: f.chat,
    daySummary: FakeDaySummary(),
    devices: f.devices,
    push: f.push,
    developerEmails: f.developerEmails,
    demo: true,
  );

  final AppClock clock;
  final AuthService auth;
  final SalesRepository sales;
  final PurchasesRepository purchases;
  final CustomersRepository customers;
  final ExpensesRepository expenses;
  final CashClosesRepository cashCloses;
  final StockRepository stock;
  final MembersRepository members;
  final ActivityRepository activity;
  final SettingsRepository settings;
  final PriceSnapshotsRepository priceSnapshots;
  final PricesService prices;
  final SyncService sync;
  final FreeVersionService freeVersion;
  final LicenseService license;
  final AdminRepository admin;
  final InvitesRepository invites;

  /// «الكسر» (tool, REFERENCE §26).
  final ScrapRepository scrap;

  /// «الورشة» (tool, REFERENCE §26).
  final WorkshopRepository workshops;

  /// «التفصيل» و«التصليح».
  final OrdersRepository orders;

  /// «المعروضات»; null = not offered.
  final PiecesRepository? pieces;

  /// Saved photos of [pieces]; null = they are inside the piece (showcase).
  final PiecePhotos? piecePhotos;

  /// «صورة الحساب» (Saudi base); null = the letter only (Dar Dahab).
  final AvatarStore? avatars;

  /// Saved «المسودات»; null = only in memory (showcase).
  final SaleDraftsRepository? drafts;

  /// Records of the diamond tools (v187).
  final DiamondRepository? diamond;

  /// «الأفرع» (REFERENCE §44); null = a single shop (every real shop).
  final BranchStore? branches;

  /// Local write lock (old / long-offline copies stop saving); null = none.
  final WriteLock? writeLock;

  /// Shop's seasonal theme + the device's «ثلج» switch (null = in-memory).
  final SeasonalThemeStore? seasonalTheme;

  /// «الدعم الفني» (owner lets tech support see the numbers); null = hidden.
  final SupportAccessService? supportAccess;

  /// «مفاتيح الأدوات» (v145): open tools of this shop; null = none open.
  final FeatureStore? features;

  /// «شو الجديد»: release videos offered to this shop; null = none.
  final WhatsNewStore? whatsNew;

  /// Server space (REFERENCE §21); null = not offered.
  final StorageService? storage;

  /// «راسل الدعم» (owner ↔ developer); null = not offered.
  final SupportChatService? supportChat;

  /// «الدعم الفني» as a session (v201); null = the open thread.
  final SupportSessionService? supportSessions;

  /// «اطلب الموافقة من الدعم» on a device waiting for approval (v202); null =
  /// no button (Dar Dahab, older servers).
  final DeviceHelpService? deviceHelp;

  /// Translates the chats; null = this backend cannot.
  final Translator? translator;

  /// «المراسلة» (owner / manager ↔ staff); null = not offered.
  final ChatService? chat;

  /// «رسالة نهاية اليوم» (owner); null = not offered.
  final DaySummaryService? daySummary;
  final DevicesService? devices;

  /// «دخول الدعم بموافقة المحل» (v199); null = not offered (Dar Dahab, demo).
  final SupportConsentService? supportConsent;

  /// The daily encrypted copy kept on this device.
  final DeviceBackup? deviceBackup;

  /// Puts a copy back on an empty server; null = not offered.
  final ShopRestore? restore;

  /// «فعّل الإشعارات» (web only for now); null = not offered.
  final PushService? push;

  /// Developer e-mails known locally (lower case): never listed among the
  /// shop's staff. The live app ships none (the developer's e-mail is not in
  /// the app); there the server's `members_select` already hides the row.
  final Set<String> developerEmails;

  /// In-memory demo data (login screen lists the demo accounts).
  final bool demo;
}

/// Overridden in `main()`: Supabase backend (production) or, only with
/// `--dart-define=DEMO=true`, the fake. This default exists for tests only:
/// in-memory demo data (tests: override with
/// `dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner)))`).
final dataBackendProvider = Provider<DataBackend>((ref) => DataBackend.fake(FakeBackend()));

final clockProvider = Provider<AppClock>((ref) => ref.watch(dataBackendProvider).clock);
final authServiceProvider = Provider<AuthService>((ref) => ref.watch(dataBackendProvider).auth);
final salesRepoProvider = Provider<SalesRepository>((ref) => ref.watch(dataBackendProvider).sales);
final purchasesRepoProvider = Provider<PurchasesRepository>((ref) => ref.watch(dataBackendProvider).purchases);
final customersRepoProvider = Provider<CustomersRepository>((ref) => ref.watch(dataBackendProvider).customers);
final scrapRepoProvider = Provider<ScrapRepository>((ref) => ref.watch(dataBackendProvider).scrap);
final ordersRepoProvider = Provider<OrdersRepository>((ref) => ref.watch(dataBackendProvider).orders);
/// Null unless the shop is offered them and the server opened «المعروضات».
final piecesRepoProvider = Provider<PiecesRepository?>(
  (ref) => ref.watch(featureOpenProvider(Features.displayPieces)) ? ref.watch(dataBackendProvider).pieces : null,
);

/// The store of account pictures: the Saudi base app only.
final avatarStoreProvider = Provider<AvatarStore?>((ref) => HomeShop.saudi ? ref.watch(dataBackendProvider).avatars : null);

/// The signed-in account's picture (null = the letter).
final myAvatarProvider = FutureProvider<Uint8List?>((ref) async {
  final s = ref.watch(avatarStoreProvider);
  final u = ref.watch(currentUserProvider.select((u) => u?.id));
  if (s == null || u == null) return null;
  void changed() => ref.invalidateSelf();
  s.addListener(changed);
  ref.onDispose(() => s.removeListener(changed));
  return s.read(u);
});

/// Bytes of a saved piece photo (null = not on this device and not reachable).
final piecePhotoProvider = FutureProvider.autoDispose.family<Uint8List?, String>(
  (ref, path) async => path.startsWith('assets/')
      ? (await rootBundle.load(path)).buffer.asUint8List() // showcase sample
      : ref.watch(dataBackendProvider).piecePhotos?.read(path),
);
/// Yearly days of the customers, and the gold prices waited for; empty where
/// the shop has no diamond tools.
final occasionsProvider = StreamProvider<List<Occasion>>((ref) => ref.watch(dataBackendProvider).diamond?.watchOccasions() ?? Stream.value(const []));
final priceTargetsProvider = StreamProvider<List<PriceTarget>>((ref) => ref.watch(dataBackendProvider).diamond?.watchTargets() ?? Stream.value(const []));
final showLinksProvider = StreamProvider<List<ShowLink>>((ref) => ref.watch(dataBackendProvider).diamond?.watchLinks() ?? Stream.value(const []));
final workshopRepoProvider = Provider<WorkshopRepository>((ref) => ref.watch(dataBackendProvider).workshops);
final expensesRepoProvider = Provider<ExpensesRepository>((ref) => ref.watch(dataBackendProvider).expenses);
final cashClosesRepoProvider = Provider<CashClosesRepository>((ref) => ref.watch(dataBackendProvider).cashCloses);
final stockRepoProvider = Provider<StockRepository>((ref) => ref.watch(dataBackendProvider).stock);
final membersRepoProvider = Provider<MembersRepository>((ref) => ref.watch(dataBackendProvider).members);
final activityRepoProvider = Provider<ActivityRepository>((ref) => ref.watch(dataBackendProvider).activity);
final settingsRepoProvider = Provider<SettingsRepository>((ref) => ref.watch(dataBackendProvider).settings);
final priceSnapshotsRepoProvider = Provider<PriceSnapshotsRepository>((ref) => ref.watch(dataBackendProvider).priceSnapshots);
final pricesServiceProvider = Provider<PricesService>((ref) => ref.watch(dataBackendProvider).prices);
final syncServiceProvider = Provider<SyncService>((ref) => ref.watch(dataBackendProvider).sync);
final licenseServiceProvider = Provider<LicenseService>((ref) => ref.watch(dataBackendProvider).license);
final adminRepoProvider = Provider<AdminRepository>((ref) => ref.watch(dataBackendProvider).admin);
final invitesRepoProvider = Provider<InvitesRepository>((ref) => ref.watch(dataBackendProvider).invites);
final developerEmailsProvider = Provider<Set<String>>((ref) => ref.watch(dataBackendProvider).developerEmails);
final writeLockProvider = Provider<WriteLock?>((ref) => ref.watch(dataBackendProvider).writeLock);
final seasonalThemeStoreProvider = Provider<SeasonalThemeStore>((ref) => ref.watch(dataBackendProvider).seasonalTheme ?? SeasonalThemeStore.memory());

/// Active seasonal theme of the shop and the device's switch.
final seasonalThemeStateProvider = StreamProvider<SeasonalThemeState>((ref) => ref.watch(seasonalThemeStoreProvider).watch());
final supportAccessServiceProvider = Provider<SupportAccessService?>((ref) => ref.watch(dataBackendProvider).supportAccess);

/// The owner allows tech support to see the shop's numbers (default false).
final supportNumbersVisibleProvider = StreamProvider<bool>((ref) {
  final s = ref.watch(supportAccessServiceProvider);
  return s == null ? Stream.value(false) : s.watch();
});

/// «وضع الخصوصية»: the developer account sees ★★★ instead of every business
/// number until the shop owner allows tech support (`support_numbers_visible`).
/// Owners and staff are never masked. Unknown yet (loading) → masked.
final numbersMaskedProvider = Provider<bool>((ref) {
  final dev = ref.watch(currentUserProvider)?.isDeveloper ?? false;
  if (!dev) return false;
  return !(ref.watch(supportNumbersVisibleProvider).value ?? false);
});
final freeVersionServiceProvider = Provider<FreeVersionService>((ref) => ref.watch(dataBackendProvider).freeVersion);

// ---- ready-made streams ----

final authStateProvider = StreamProvider<AuthState>((ref) => ref.watch(authServiceProvider).watch());

/// Signed-in user (null while signed out / loading).
final currentUserProvider = Provider<AppUser?>((ref) => ref.watch(authStateProvider).value?.user);

/// Role of the signed-in user; use `role?.canEditSales ?? false` etc.
final currentRoleProvider = Provider<Role?>((ref) => ref.watch(currentUserProvider)?.role);

final pricesStateProvider = StreamProvider<PricesState>((ref) => ref.watch(pricesServiceProvider).watch());
/// The shop's name as its server has it; '' until it answered.
final serverShopNameProvider = Provider<String>((ref) => ref.watch(licenseStateProvider.select((s) => s.value?.info?.shopName ?? '')));
final licenseStateProvider = StreamProvider<LicenseState>((ref) => ref.watch(licenseServiceProvider).watch());

/// Short messages about a write the server did not take.
final syncNoticesProvider = StreamProvider<({int at, String text})>((ref) {
  var n = 0; // the same words twice are two messages
  return ref.watch(syncServiceProvider).notices.map((t) => (at: ++n, text: t));
});
final syncStateProvider = StreamProvider<SyncState>((ref) => ref.watch(syncServiceProvider).watch());

/// Why writes are refused right now ([WriteLockReason.none] without a lock).
/// Time-based reasons change without an event: widgets re-read
/// `WriteLock.reason` on a timer / resume as well.
final writeLockReasonProvider = StreamProvider<WriteLockReason>((ref) {
  final l = ref.watch(writeLockProvider);
  return l == null ? Stream.value(WriteLockReason.none) : l.watch();
});
final shopSettingsProvider = StreamProvider<ShopSettings>((ref) => ref.watch(settingsRepoProvider).watchSettings());

/// Today's ISO date per [clockProvider] (demo: 2026-11-05).
///
/// Re-read by [TodayNotifier.refresh] when the app resumes and at local
/// midnight (see `GoldShopApp`), so an app left open overnight moves on.
class TodayNotifier extends Notifier<String> {
  @override
  String build() => ref.watch(clockProvider).today();

  /// Re-reads the clock; updates listeners only when the day changed.
  void refresh() {
    final t = ref.read(clockProvider).today();
    if (t != state) state = t;
  }
}

final todayProvider = NotifierProvider<TodayNotifier, String>(TodayNotifier.new);

/// Server space of the shop (null when the backend has none).
/// Devices of the shop for its owner; an error or a server without v157 = off.
final shopDevicesProvider = FutureProvider.autoDispose<ShopDevices>((ref) async {
  final svc = ref.watch(dataBackendProvider).devices;
  if (svc == null) return const ShopDevices();
  try {
    return await svc.load();
  } catch (_) {
    return const ShopDevices();
  }
});

final chatProvider = Provider<ChatService?>((ref) => ref.watch(dataBackendProvider).chat);
final supportConsentProvider = Provider<SupportConsentService?>((ref) => ref.watch(dataBackendProvider).supportConsent);
final supportChatProvider = Provider<SupportChatService?>((ref) => ref.watch(dataBackendProvider).supportChat);
final supportSessionsProvider = Provider<SupportSessionService?>((ref) => ref.watch(dataBackendProvider).supportSessions);
final deviceHelpProvider = Provider<DeviceHelpService?>((ref) => ref.watch(dataBackendProvider).deviceHelp);
final pushServiceProvider = Provider<PushService?>((ref) => ref.watch(dataBackendProvider).push);
final deviceBackupProvider = Provider<DeviceBackup?>((ref) => ref.watch(dataBackendProvider).deviceBackup);
final shopRestoreProvider = Provider<ShopRestore?>((ref) => ref.watch(dataBackendProvider).restore);
final storageServiceProvider = Provider<StorageService?>((ref) => ref.watch(dataBackendProvider).storage);

/// Pieces on display that are not sold (empty when not offered).
final availablePiecesProvider = StreamProvider<List<ShopPiece>>((ref) => ref.watch(piecesRepoProvider)?.watchAvailable() ?? Stream.value(const []));

// ---- «مفاتيح الأدوات» (v145, REFERENCE §26) ----

/// Keys open for this shop (the new tools the server opened, plus the
/// default-open plan keys it did not close; see [FeatureStore.isOpen]).
final openFeaturesProvider = StreamProvider<Set<String>>((ref) {
  final f = ref.watch(dataBackendProvider).features;
  return f == null ? Stream.value(Features.defaultOpen) : f.watch();
});

/// One key open? Unknown yet (loading) → a new tool is closed, so a locked
/// tool never flashes on screen; a default-open key ([Features.defaultOpen])
/// is open.
final featureOpenProvider = Provider.family<bool, String>((ref, key) {
  return ref.watch(openFeaturesProvider).value?.contains(key) ?? Features.defaultOpen.contains(key);
});

/// Karats the hub lets the shop sell and show (v204); null = no say.
final karatsEnabledProvider = Provider<Set<int>?>((ref) {
  ref.watch(openFeaturesProvider); // a new answer of the server
  return ref.watch(dataBackendProvider).features?.karatsEnabled;
});

/// The plan's employee limit (`my_features().staff`); no limit when unknown.
final staffQuotaProvider = StreamProvider<StaffQuota>((ref) {
  final f = ref.watch(dataBackendProvider).features;
  return f == null ? Stream.value(const StaffQuota()) : f.watchStaff();
});

// ---- «شو الجديد» ----

/// Release videos offered to this shop + builds already watched.
final whatsNewStateProvider = StreamProvider<WhatsNewState>((ref) {
  final w = ref.watch(dataBackendProvider).whatsNew;
  return w == null ? Stream.value(const WhatsNewState()) : w.watch();
});

// ---- «الأفرع» ----

final branchStoreProvider = Provider<BranchStore?>((ref) => ref.watch(dataBackendProvider).branches);

/// The same store while the shop has several branches and the tool is open;
/// null = the screens show one shop.
final branchesProvider = Provider<BranchStore?>((ref) {
  ref.watch(branchTickProvider);
  final s = ref.watch(branchStoreProvider);
  return s != null && ref.watch(featureOpenProvider(Features.branches)) && s.active ? s : null;
});

/// Changes whenever branch data does; watch it next to [branchesProvider].
final branchTickProvider = StreamProvider<int>((ref) => ref.watch(branchStoreProvider)?.watch() ?? Stream.value(0));
