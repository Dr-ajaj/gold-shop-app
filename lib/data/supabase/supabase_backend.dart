import '../backup/backup_vault.dart';
import '../backup/device_backup.dart';
import '../backup/shop_restore.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show Random, min;

import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../core/config/env.dart';
import '../../features/settings/data/sha256.dart';
import '../../features/settings/data/update_service.dart';
import '../contracts.dart';
import '../fake/fake_backend.dart';
import '../fake/fake_branches.dart';
import '../avatar/avatar_store.dart';
import '../pieces/piece_photos.dart';
import '../prices/live_prices_service.dart';
import '../providers.dart';
import '../push/push_service.dart';
import '../push/web_token.dart';
import '../sync/feature_store.dart';
import '../sync/seasonal_theme_store.dart';
import '../sync/support_access_store.dart';
import '../sync/whats_new_store.dart';
import '../sync/sync_errors.dart';
import '../sync/sync_queue.dart';
import '../storage/storage.dart';
import '../chat/translator.dart';
import '../support_chat/mic_recorder.dart';
import '../support_consent/support_consent.dart';
import '../support_chat/support_chat.dart';
import '../support_chat/support_session.dart';
import '../devices/device_help.dart';
import '../sync/write_lock.dart';
import '../watch.dart';
import 'admin_backend.dart';
import 'free_version.dart';
import 'paging.dart';
import 'supabase_chat.dart';
import 'supabase_day_summary.dart';

/// Offline-first Supabase backend.
///
/// The in-memory store of [FakeBackend] (same queries, same role rules as
/// RLS) is the local cache; it is persisted to [store] and every write is
/// queued in a durable [SyncQueue]. [SyncEngine] pushes the queue in order
/// when online, then pulls fresh rows. Nothing leaves the queue until the
/// server accepted it; RLS rejections are parked, not dropped.
final _confirmUrl = '${downloadPageUrl(Env.shop)}confirmed.html';
final _resetUrl = '${downloadPageUrl(Env.shop)}reset.html';

class SupabaseBackend {
  SupabaseBackend._(this.client, this.store, this.local, this.queue, this.appVersion, this.appBuild);

  final sb.SupabaseClient client;
  final KeyValueStore store;
  final FakeBackend local;
  final SyncQueue queue;
  late final SyncEngine engine;
  late final SupabaseAuthService auth;
  late final LivePricesService prices;
  late final SupabaseLicenseService license;

  /// Local write lock (see [WriteLock]); checked by every local write.
  late final WriteLock lock;

  /// Shop's seasonal theme (from `access_status`, kept offline) + the «ثلج» switch.
  late final SeasonalThemeStore themes;

  /// «الدعم الفني» of the shop (from `access_status`, kept offline).
  late final SupportAccessStore support;

  /// Daily encrypted copy on this device (null = no place to keep it).
  DeviceBackup? deviceBackup;

  /// Set once a full pull succeeded (the copy never holds a half-loaded shop).
  bool _pulled = false;

  /// Dotted app version, sent with every sign-in record.
  final String appVersion;

  /// Build number (pubspec `+N`), registered per session for the server's
  /// minimum-build gate (`register_client`).
  final int appBuild;
  String? shopId;

  /// Per sale: its `updated_at` as last read from the server ('' = never
  /// edited), exactly as written there. An edit is refused when the server
  /// has moved on (v166).
  final Map<String, String> saleBase = {};

  /// Developer's hub «قاعدة البيانات» (null = this shop has none).
  sb.SupabaseClient? hub;

  /// This app's shop id in the hub (`shops/<id>`).
  String hubShopId = '';

  /// [hubUrl] / [hubKey]: shop.json `hub_url` / `hub_key` (publishable key).
  /// The open tools as the server has them now; the last answer stays on error.
  Future<void> refreshFeatures() async {
    try {
      await local.features.apply(await client.rpc('my_features'), now: local.clock.now());
    } catch (_) {}
  }

  static Future<SupabaseBackend> open({
    required sb.SupabaseClient client,
    required KeyValueStore store,
    String appVersion = '',
    int appBuild = 0,
    String hubUrl = '',
    String hubKey = '',
    String hubShopId = '',
    BackupVault? backupVault,
    bool waitForSignIn = true,
  }) async {
    final local = FakeBackend(clock: const SystemClock(), seed: false);
    final q = SyncQueue(store);
    await q.load();
    final b = SupabaseBackend._(client, store, local, q, appVersion, appBuild);
    await b._loadCache();
    // Written by a build that did not store the account: whoever is signed in.
    final signedIn = client.auth.currentUser?.id;
    if (signedIn != null) q.claim(b._cacheUser ?? signedIn);
    if (backupVault != null) {
      b.deviceBackup = DeviceBackup(vault: backupVault, shopId: hubShopId, snapshot: () => b.shopId != null && b._pulled ? b.snapshotJson() : null);
    }
    b.license = SupabaseLicenseService(store: store, clock: local.clock, recheck: () => b.auth.recheck(), onChange: local.license.set);
    await b.license.load();
    final withHub = hubUrl.isNotEmpty && hubKey.isNotEmpty && hubShopId.isNotEmpty;
    if (withHub) {
      b.hub = sb.SupabaseClient(hubUrl, hubKey, authOptions: const sb.AuthClientOptions(autoRefreshToken: false));
      b.hubShopId = hubShopId;
    }
    b.lock = WriteLock(store: store, clock: local.clock, currentBuild: appBuild, hubEnabled: withHub);
    await b.lock.load();
    local.writeLock = b.lock;
    b.themes = SeasonalThemeStore(store);
    await b.themes.load();
    b.support = SupportAccessStore(store);
    await b.support.load();
    local.supportAccess = b.support; // developer writes refused while hidden
    local.features = FeatureStore(store);
    await local.features.load();
    local.whatsNew = WhatsNewStore(store);
    await local.whatsNew.load();
    if (HomeShop.saudi) {
      local.branches = BranchStore(local);
      // On the web a photo is kept only until it is sent.
      local.pieces.photos = PiecePhotos(
        store: store,
        keepDownloads: !kIsWeb,
        download: (path) async => b.shopId == null ? null : await client.storage.from(PiecePhotos.bucket).download('${b.shopId}/$path'),
      );
      // «صورة الحساب»: in the photo bucket, beside the pieces' folder. Until
      // the server takes it (proposed rules of 2026-12-30), it stays here.
      String avatar(String user) {
        final shop = b.shopId;
        if (shop == null) throw StateError('no shop yet');
        return '$shop/${AvatarStore.pathOf(user)}';
      }

      local.avatars = AvatarStore(
        store: store,
        upload: (user, bytes) => client.storage.from(PiecePhotos.bucket).uploadBinary(avatar(user), bytes, fileOptions: const sb.FileOptions(contentType: 'image/webp', upsert: true)),
        download: (user) => client.storage.from(PiecePhotos.bucket).download(avatar(user)),
        remove: (user) => client.storage.from(PiecePhotos.bucket).remove([avatar(user)]),
      );
    }
    b.engine = SyncEngine(b);
    b.auth = SupabaseAuthService(b);
    b.prices = LivePricesService(
      settings: local.settings,
      snapshots: local.priceSnapshots,
      clock: local.clock,
      server: b.serverPrices,
      // The Saudi base app: its market follows the chosen currency (§74).
      saudiNow: HomeShop.saudi ? () => AppMarket.saudi : null,
      repull: HomeShop.saudi ? () => b.engine.pullPrices() : null,
      every: HomeShop.saudi ? LivePricesService.autoEvery : null,
      autoAllowed: () => local.features.isOpen(Features.autoPrices),
    );
    local.goldBefore = (t) async {
      if (b.shopId == null) return null;
      var q = client.from('price_snapshots').select().eq('shop_id', b.shopId!).lt('taken_at', t.toUtc().toIso8601String()).neq('gold', '{}');
      // As in pullPrices: only prices of the market of now (no Telegram
      // dollar in the Syrian one, owner 2026-12-29).
      if (HomeShop.saudi) q = AppMarket.saudi ? q.not('source', 'in', '(sp_today,telegram)') : q.not('source', 'in', '(world,telegram)');
      final r = await q.order('taken_at', ascending: false).limit(1).timeout(const Duration(seconds: 12));
      return r.isEmpty ? null : PriceSnapshot.fromRow(r.first.cast());
    };
    local.writeHook = (t, k, r) => unawaited(b.engine.enqueue(t, k, r));
    // Not waiting: the app opens on its splash screen meanwhile
    // ([AuthStatus.unknown]) instead of an empty page.
    waitForSignIn ? await b.auth.restore() : unawaited(b.auth.restoreInBackground());
    return b;
  }

  DataBackend get data => DataBackend(
    clock: local.clock,
    auth: auth,
    sales: local.sales,
    purchases: local.purchases,
    customers: local.customers,
    expenses: local.expenses,
    cashCloses: local.cashCloses,
    stock: local.stock,
    members: local.members,
    activity: _RemoteActivity(this),
    settings: local.settings,
    priceSnapshots: local.priceSnapshots,
    prices: prices,
    sync: engine,
    freeVersion: platformFreeVersion(),
    license: license,
    admin: SupabaseAdminRepository(client),
    invites: SupabaseInvitesRepository(this),
    scrap: local.scrap,
    workshops: local.workshops,
    orders: local.orders,
    pieces: HomeShop.saudi ? local.pieces : null,
    piecePhotos: local.pieces.photos,
    avatars: HomeShop.saudi ? local.avatars : null,
    drafts: HomeShop.saudi ? local.drafts : null,
    diamond: HomeShop.saudi ? local.diamond : null,
    // «الأفرع» and «لوحة المالك» read this store; without it the two rows of
    // «أدوات المحل» stayed locked even with the tools open (2026-12-29).
    branches: HomeShop.saudi ? local.branches : null,
    writeLock: lock,
    seasonalTheme: themes,
    supportAccess: SupabaseSupportAccess(this),
    features: local.features,
    whatsNew: local.whatsNew,
    storage: SupabaseStorageService(this),
    supportChat: SupabaseSupportChat(this),
    supportSessions: HomeShop.saudi ? SupabaseSupportSessions(this) : null,
    deviceHelp: HomeShop.saudi ? SupabaseDeviceHelp(this) : null,
    translator: SupabaseTranslator(this),
    chat: HomeShop.saudi ? SupabaseChat(this) : null,
    daySummary: HomeShop.saudi ? SupabaseDaySummary(this) : null,
    devices: SupabaseDevices(this),
    supportConsent: HomeShop.saudi ? SupabaseSupportConsent(client) : null,
    push: webPushSupported() ? SupabasePush(this) : null,
    deviceBackup: deviceBackup,
    restore: deviceBackup == null ? null : ShopRestore(shopId: hubShopId.isEmpty ? deviceBackup!.shopId : hubShopId, available: () => holdsNothing, send: restore),
    developerEmails: local.developerEmails,
  );

  /// Asks this shop's `fetch-prices` Edge Function to fetch now, then pulls the
  /// stored snapshots. Null when the server can't be used (signed out, offline,
  /// function not deployed yet…) — the app then fetches on the device as before.
  Future<ServerPricesResult?> serverPrices() async {
    final shop = shopId;
    if (shop == null || client.auth.currentSession == null) return null;
    try {
      final res = await client.functions.invoke('fetch-prices').timeout(const Duration(seconds: 30));
      final r = ServerPricesResult.fromResponse(res.data, shop);
      if (r == null) return null;
      await engine.pullPrices();
      return r;
    } catch (_) {
      return null;
    }
  }

  /// Asks the developer's hub whether the developer still has access to this
  /// shop's Supabase (`shop_gate`, decision 2026-12-09). Locked → read-only
  /// until restored. No answer keeps the last one (the hub not answering for
  /// more than [WriteLock.maxOffline] locks too). Never throws.
  Future<void> checkHub() async {
    final h = hub;
    if (h == null) return;
    try {
      final r = await h.rpc('shop_gate', params: {'p_shop_id': hubShopId}).timeout(const Duration(seconds: 20));
      await lock.markHub(locked: (r as Map)['locked'] == true);
    } catch (_) {}
  }

  String? _registered;

  /// Tells the server this session's build (once per session). Writes from a
  /// session below `app_config.min_build` are refused (SQLSTATE GS426, which
  /// the queue keeps as "not sent yet"). Never throws.
  Future<void> registerClient() async {
    final s = client.auth.currentSession;
    if (s == null) return;
    final key = sessionIdOf(s.accessToken) ?? s.refreshToken ?? s.accessToken;
    if (_registered == key) return;
    try {
      final r = await client.rpc('register_client', params: {'p_build': appBuild, 'p_platform': kIsWeb ? 'web' : Platform.operatingSystem});
      _registered = key;
      // The shop's own server asks for a newer build (the developer forced
      // an update for this shop from the hub, or a required release): lock
      // data entry and let the «تحديث مطلوب» gate cover the app.
      final min = r is Map ? (r['min_build'] as num?)?.toInt() ?? 0 : 0;
      if (appBuild > 0 && min > appBuild) await lock.markRequiredBuild(min);
    } catch (_) {}
    await registerDevice();
    if (!await registerPush(ask: false)) unawaited(_autoAskPush());
  }

  /// First sign-in on this browser: the permission question comes by itself
  /// with the first tap (no button), then the token is saved.
  Future<void> _autoAskPush() async {
    if (!webPushSupported()) return;
    if (await webPushAutoAsk() == 'granted') await registerPush(ask: false);
  }


  int? _version;

  /// `server_version()` of this shop's server; 0 = an old server without it.
  Future<int> serverVersion() async {
    if (_version case final v?) return v;
    try {
      return _version = (await client.rpc('server_version') as num).toInt();
    } on sb.PostgrestException catch (e) {
      if (e.code == 'PGRST202' || e.code == '42883') return _version = 0;
      rethrow;
    }
  }

  /// Push notifications through «قاعدة البيانات» (v143, web only for now):
  /// saves this browser's Firebase token on the shop server. [ask] shows the
  /// browser's permission question (only from a tap). Never throws.
  Future<bool> registerPush({required bool ask}) async {
    final shop = shopId;
    if (shop == null || !webPushSupported()) return false;
    try {
      final token = await webPushToken(ask: ask);
      if (token.isEmpty) return false;
      await client.rpc('register_push_token', params: {'p_shop': shop, 'p_token': token, 'p_platform': 'web'});
      return true;
    } catch (_) {
      return false;
    }
  }

  /// «حظر الأجهزة» (v142): tells the server this device's random id, so the
  /// developer can block it. A blocked device gets access_status «blocked»
  /// (the usual developer-block screen). Never throws; old servers ignore it.
  Future<void> registerDevice() async {
    try {
      final id = await (_deviceId ??= _readDeviceId());
      final platform = kIsWeb ? 'web' : Platform.operatingSystem;
      final phone = await _phone();
      final params = {
        'p_device': id,
        'p_platform': platform,
        // Android/iOS usually answer «localhost»: no useful name there.
        'p_label': phone?.model ?? (kIsWeb || Platform.localHostname == 'localhost' ? '' : Platform.localHostname),
        'p_build': appBuild,
      };
      Object? r;
      try {
        r = await client.rpc('register_device', params: {...params, 'p_hardware': ?phone?.id});
      } on sb.PostgrestException {
        if (phone == null) rethrow;
        r = await client.rpc('register_device', params: params); // server before v157
      }
      if (r is Map && r['blocked'] == true) await license.refresh();
    } catch (_) {}
  }

  /// This install's id, made once: the first sign-in registers from two places
  /// at the same moment, and both must send the same one.
  Future<String>? _deviceId;

  Future<String> _readDeviceId() async {
    final saved = await store.read('device_id');
    if (saved != null && saved.length >= 16) return saved;
    final r = Random.secure();
    final id = base64Url.encode([for (var i = 0; i < 18; i++) r.nextInt(256)]).replaceAll('=', '');
    await store.write('device_id', id);
    return id;
  }

  static const _deviceChannel = MethodChannel('app.goldshop/device');

  /// Installed Android app: the phone's id for this app (kept after a
  /// reinstall, reset only by a factory reset) and its model. Null elsewhere:
  /// browsers, iOS and Windows give nothing that lasts.
  Future<({String id, String model})?> _phone() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final m = await _deviceChannel.invokeMapMethod<String, String>('info');
      final id = m?['id'] ?? '';
      return id.isEmpty ? null : (id: id, model: m?['model'] ?? '');
    } catch (_) {
      return null;
    }
  }

  // ---- local cache persistence ----
  Timer? _saveT;
  void scheduleSave() {
    _saveT?.cancel();
    _saveT = Timer(const Duration(milliseconds: 400), saveCache);
  }

  Future<void> saveCache() => store.write('cache', jsonEncode({...snapshotJson(), 'user': _cacheUser, 'sale_base': saleBase}));

  /// Whose data the cache holds.
  String? _cacheUser;

  /// Goes up when the cache is emptied, so a pull still running stops there.
  int _epoch = 0;

  /// [id] signed in here: another account's data does not stay on screen, and
  /// its unsent writes wait for it ([SyncQueue.user]).
  Future<void> _adoptUser(String id) async {
    if (_cacheUser != null && _cacheUser != id) await clearDevice();
    _cacheUser = id;
    queue.user = id;
  }

  /// Empties this device of the shop's records. Unsent writes stay queued for
  /// the account that made them.
  Future<void> clearDevice() async {
    _epoch++;
    _saveT?.cancel();
    queue.user = null;
    _cacheUser = null;
    _pulled = false;
    shopId = null;
    saleBase.clear();
    for (final t in <Map<Object?, Object?>>[
      local.salesT, local.purchasesT, local.customersT, local.debtPaymentsT, local.customerDebtsT, local.expensesT, local.closesT, //
      local.membersT, local.scrapT, local.workshopsT, local.workshopMovesT, local.ordersT, //
      local.pieces.piecesT, local.drafts.draftsT, local.diamond.occasionsT, local.diamond.targetsT, local.diamond.linksT,
    ]) {
      t.clear();
    }
    local.branches?.clear();
    local.openingT.updateAll((_, _) => 0);
    local.snapshotsT.clear();
    local.activityT.clear();
    local.settingsV = const ShopSettings();
    await store.write('cache', '{}');
    local.changed();
  }

  /// Everything the shop holds on this device: the offline cache, and the
  /// content of the daily encrypted copy.
  Map<String, Object?> snapshotJson() => {
      'shop_id': shopId,
      'sales': [for (final s in local.salesT.values) s.toJson()],
      'purchases': [for (final p in local.purchasesT.values) p.toJson()],
      'customers': [for (final c in local.customersT.values) c.toJson()],
      'debt_payments': [for (final d in local.debtPaymentsT.values) d.toJson()],
      'customer_debts': [for (final d in local.customerDebtsT.values) d.toJson()],
      'expenses': [for (final e in local.expensesT.values) e.toJson()],
      'cash_closes': [for (final c in local.closesT.values) c.toJson()],
      'stock': {for (final e in local.openingT.entries) '${e.key}': e.value},
      'members': [for (final m in local.membersT.values) m.toJson()],
      'snapshots': [for (final s in local.snapshotsT.take(20)) s.toJson()],
      'scrap_purchases': [for (final s in local.scrapT.values) s.toJson()],
      'workshops': [for (final w in local.workshopsT.values) w.toJson()],
      'shop_orders': [for (final o in local.ordersT.values) o.toJson()],
      'workshop_moves': [for (final m in local.workshopMovesT.values) m.toJson()],
      if (HomeShop.saudi) 'display_pieces': [for (final p in local.pieces.piecesT.values) p.toJson()],
      if (HomeShop.saudi) 'sale_drafts': [for (final d in local.drafts.draftsT.values) d.toJson()],
      if (HomeShop.saudi) 'customer_occasions': [for (final o in local.diamond.occasionsT.values) o.toRow()],
      if (HomeShop.saudi) 'price_targets': [for (final t in local.diamond.targetsT.values) t.toJson()],
      if (HomeShop.saudi) 'show_links': [for (final x in local.diamond.linksT.values) x.toJson()],
      if (local.branches case final s? when s.names.isNotEmpty)
        for (final t in BranchStore.tables) t: [...s.rows[t]!.values],
      'settings': local.settingsV.toKv(),
  };

  /// A pulled shop with no record at all, and nothing waiting to be sent.
  bool get holdsNothing =>
      shopId != null &&
      _pulled &&
      queue.ops.isEmpty &&
      local.auth.current.user?.role == Role.owner &&
      [
        local.salesT, local.purchasesT, local.customersT, local.expensesT, local.closesT, local.debtPaymentsT, local.customerDebtsT, //
        local.scrapT, local.workshopsT, local.workshopMovesT, local.ordersT, local.pieces.piecesT, local.drafts.draftsT, local.diamond.occasionsT, local.diamond.targetsT, local.diamond.linksT,
      ].every((t) => t.isEmpty) &&
      (local.branches?.names.isEmpty ?? true) &&
      local.openingT.values.every((g) => g == 0);

  /// Sends a copy's content (v171 `restore_shop`): all of it or nothing. The
  /// server refuses a shop that holds anything. Then the shop is read back.
  Future<void> restore(Map<String, Object?> data) async {
    final shop = shopId;
    if (shop == null) throw DataException.permission;
    try {
      await registerClient();
      await client.rpc('restore_shop', params: {'p_shop': shop, 'p_data': restorePayload(data)});
    } on sb.PostgrestException catch (e) {
      if (isUpdateRequired(e)) await lock.markUpdateRequired();
      throw switch (e.code) {
        '42501' => DataException.permission,
        'GS409' => const DataException('not_empty', 'المحل يحتوي على بيانات، والاسترجاع لمحل فارغ فقط'),
        'GS426' => const DataException('update', 'يجب تحديث التطبيق'),
        'PGRST202' => const DataException('server', 'الخادم يحتاج إلى تحديث'),
        _ => DataException('server', tr('لم يتم الاسترجاع ({0})', [e.message])),
      };
    } on DataException {
      rethrow;
    } catch (_) {
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
    // The pictures are not in the copy: this device sends the ones it holds.
    for (final r in (data['display_pieces'] as List? ?? const [])) {
      final path = (r as Map)['photo_path'] as String?;
      if (path != null && await local.pieces.photos?.local(path) != null) await queue.enqueue('display_pieces', 'photo', {'id': r['id'], 'path': path});
    }
    await engine.syncNow();
  }

  Future<void> _loadCache() async {
    final raw = await store.read('cache');
    if (raw == null) return;
    final j = (jsonDecode(raw) as Map).cast<String, Object?>();
    List<Map<String, Object?>> l(String k) => [for (final x in (j[k] as List? ?? const [])) (x as Map).cast()];
    shopId = j['shop_id'] as String?;
    _cacheUser = j['user'] as String?;
    saleBase.addAll({for (final e in ((j['sale_base'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
    for (final r in l('sales')) {
      final s = Sale.fromJson(r);
      local.salesT[s.id] = s;
    }
    for (final r in l('purchases')) {
      final p = Purchase.fromJson(r);
      local.purchasesT[p.id] = p;
    }
    for (final r in l('customers')) {
      final c = Customer.fromJson(r);
      local.customersT[c.id] = c;
    }
    for (final r in l('debt_payments')) {
      final d = DebtPayment.fromJson(r);
      local.debtPaymentsT[d.id] = d;
    }
    for (final r in l('customer_debts')) {
      final d = CustomerDebt.fromJson(r);
      local.customerDebtsT[d.id] = d;
    }
    for (final r in l('expenses')) {
      final e = Expense.fromJson(r);
      local.expensesT[e.id] = e;
    }
    for (final r in l('cash_closes')) {
      final c = CashClose.fromJson(r);
      local.closesT[c.id] = c;
    }
    for (final e in ((j['stock'] as Map?) ?? const {}).entries) {
      local.openingT[int.parse('${e.key}')] = numOr0(e.value);
    }
    for (final r in l('members')) {
      final m = Member.fromRow(r);
      local.membersT[m.id] = m;
    }
    local.snapshotsT.addAll(l('snapshots').map(PriceSnapshot.fromJson));
    for (final r in l('scrap_purchases')) {
      final x = ScrapPurchase.fromJson(r);
      local.scrapT[x.id] = x;
    }
    for (final r in l('workshops')) {
      final x = Workshop.fromJson(r);
      local.workshopsT[x.id] = x;
    }
    for (final r in l('workshop_moves')) {
      final x = WorkshopMove.fromJson(r);
      local.workshopMovesT[x.id] = x;
    }
    for (final r in l('shop_orders')) {
      final x = ShopOrder.fromJson(r);
      local.ordersT[x.id] = x;
    }
    for (final r in l('display_pieces')) {
      final x = ShopPiece.fromRow(r);
      local.pieces.piecesT[x.id] = x;
    }
    for (final r in l('sale_drafts')) {
      final x = DraftRow.fromRow(r);
      local.drafts.draftsT[x.id] = x;
    }
    for (final r in l('customer_occasions')) {
      final x = Occasion.fromRow(r);
      local.diamond.occasionsT[x.id] = x;
    }
    for (final r in l('price_targets')) {
      final x = PriceTarget.fromRow(r);
      local.diamond.targetsT[x.id] = x;
    }
    for (final r in l('show_links')) {
      final x = ShowLink.fromRow(r);
      local.diamond.linksT[x.id] = x;
    }
    if (local.branches case final s?) {
      for (final t in BranchStore.tables) {
        s.rows[t]!.addAll({for (final r in l(t)) BranchStore.keyOf(t, r): r});
      }
      s.rebuild();
    }
    if (j['settings'] is Map) local.settingsV = ShopSettings.fromKv((j['settings'] as Map).cast());
  }
}

/// Pushes the queue, pulls the tables, reports [SyncState].
class SyncEngine implements SyncService {
  SyncEngine(this.b) {
    _state = SyncState(pending: b.queue.pending);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => syncNow());
  }
  final SupabaseBackend b;
  late SyncState _state;
  final _hub = ChangeHub();
  late final Timer _timer;
  Future<void>? _running;

  @override
  SyncState get current => _state;
  @override
  Stream<SyncState> watch() => _hub.watch(() => _state);

  void _set(SyncState s) {
    _state = s;
    _hub.notify();
  }

  Future<void> enqueue(String table, String kind, Map<String, Object?> row) async {
    // The copy of the sale this write was made on (v166, see [_saveRecords]).
    if (kind == 'sale' && row['updated_at'] == null && row['deleted_at'] == null) b.saleBase['${row['id']}'] = 'new';
    if (kind == 'records') b.saleBase.addAll({for (final s in row['sales'] as List) '${(s as Map)['id']}': 'new'});
    final base = kind == 'sale' ? b.saleBase['${row['id']}'] : null;
    await b.queue.enqueue(table, kind, base == null ? row : {...row, 'base': base});
    b.scheduleSave();
    _set(_state.copyWith(pending: b.queue.pending));
    unawaited(syncNow());
  }

  @override
  Future<void> syncNow() => _running ??= _sync().whenComplete(() => _running = null);

  Future<void> _sync() async {
    if (b.shopId == null || b.client.auth.currentSession == null) return;
    _set(_state.copyWith(syncing: true));
    try {
      await b.registerClient();
      // v148: a member row over the plan's employee limit is refused with
      // `staff_limit_reached` (P0001); parked like the other refusals.
      var staffLimit = false;
      SyncOp? conflict, refused;
      String? toolLimit; // v162: over the shop's own limits, same rule
      await b.queue.flush(_send, isRejection: (e, op) {
        if (e is sb.PostgrestException && isStaffLimitMessage(e.message)) return staffLimit = true;
        // A photo the store refuses must not hold back the rest of the queue.
        if (e is sb.StorageException) return photoRefused(e.statusCode);
        if (e is sb.PostgrestException && isFeatureLimitMessage(e.message)) {
          toolLimit = e.hint == 'karats' && b.local.features.karatsEnabled != null ? karatLockedMessage : pieceLimitMessage(e.hint, e.details);
          return true;
        }
        final fail = syncFailOf(e);
        if (fail == SyncFail.wait || fail == SyncFail.unknown && op.attempts < syncUnknownTries) {
          // Reached the server but it keeps failing (about ten minutes).
          if (e is sb.PostgrestException && op.attempts == 20) unawaited(_tellDeveloper(op, e, stuck: true));
          return false;
        }
        if (fail == SyncFail.conflict) {
          conflict = op;
        } else {
          refused = op;
          unawaited(_tellDeveloper(op, e as sb.PostgrestException, stuck: false));
        }
        return true;
      });
      // A refused write leaves its row here different from the server's, and no
      // change there says so: read everything.
      await pull(changesOnly: !staffLimit && toolLimit == null && conflict == null && refused == null);
      await b.lock.markVerified();
      b._pulled = true;
      // Owner / manager devices only: the copy holds the whole shop. Never by
      // itself on the developer's device.
      final me = b.local.auth.current.user;
      if (me != null && !me.isDeveloper && me.role.isAdmin) unawaited(b.deviceBackup?.run() ?? Future.value());
      _set(SyncState(pending: b.queue.pending, online: true, lastSyncedAt: DateTime.now(),
          lastError: staffLimit
              ? staffLimitMessage(b.local.features.staffLimit)
              : toolLimit ?? (b.queue.rejected.isEmpty ? null : tr('{0} عمليات رفضها الخادم', [b.queue.rejected.length]))));
      if (conflict != null) {
        _notices.add(tr('عُدّل هذا البيع من جهاز آخر، ولم يُحفظ تعديلك. راجعه ثم أعد التعديل'));
      } else if (refused != null) {
        _notices.add(tr('تعذّر حفظ إحدى العمليات. راجع آخر ما أدخلته'));
      }
    } catch (e) {
      // GS426: the server wants a newer build — lock writes here too (kept
      // offline until this build is updated).
      if (isUpdateRequired(e)) await b.lock.markUpdateRequired();
      _set(_state.copyWith(syncing: false, online: false, pending: b.queue.pending, lastError: () => '$e'));
    }
  }

  final _notices = StreamController<String>.broadcast();
  @override
  Stream<String> get notices => _notices.stream;

  /// «تقارير الأعطال» of the hub: which table and which error, never the
  /// content of the record. Never throws.
  Future<void> _tellDeveloper(SyncOp op, sb.PostgrestException e, {required bool stuck}) async {
    final h = b.hub;
    if (h == null) return;
    final kind = '${stuck ? 'مزامنة متوقفة' : 'عملية مرفوضة'}: ${op.table} · ${e.code ?? '-'}';
    try {
      await h.rpc('report_crashes', params: {
        'p_shop_id': b.hubShopId,
        'p_reports': [
          {
            'fingerprint': sha256Hex('sync|$stuck|${op.table}|${op.kind}|${e.code}').substring(0, 8),
            'kind': kind,
            'message': op.kind,
            'platform': kIsWeb ? 'web' : Platform.operatingSystem,
            'app_version': b.appVersion,
            'app_build': b.appBuild,
            'count': 1,
          },
        ],
      }).timeout(const Duration(seconds: 20));
    } catch (_) {}
  }

  /// Sales with their payments (and the old gold of an exchange), all or
  /// nothing (v166). False: this server does not have it yet.
  Future<bool> _saveRecords(String shop, List<Sale> sales, List<Map<String, Object?>> purchases, {String? base}) async {
    try {
      final r = await b.client.rpc('save_records', params: {
        'p_shop': shop,
        'p_sales': [
          for (final s in sales) {'row': s.toRow(shop), 'payments': s.paymentRows(shop), 'base': ?base},
        ],
        'p_purchases': purchases,
      });
      for (final e in (r as Map).entries) {
        final v = '${e.value ?? ''}';
        b.saleBase['${e.key}'] = v;
        b.queue.rebase('${e.key}', v);
      }
      return true;
    } on sb.PostgrestException catch (e) {
      if (e.code == 'PGRST202') return false;
      rethrow;
    }
  }

  Future<void> _saveSaleOld(String shop, Sale s) async {
    final db = b.client;
    await db.from('sales').upsert(s.toRow(shop));
    await db.from('sale_payments').delete().eq('sale_id', s.id).eq('shop_id', shop);
    if (s.payments.isNotEmpty) await db.from('sale_payments').insert(s.paymentRows(shop));
  }

  Future<void> _send(SyncOp op) async {
    final db = b.client;
    final shop = b.shopId!;
    final row = {...op.row, 'shop_id': shop};
    switch (op.kind) {
      case 'sale':
        final s = Sale.fromJson(op.row);
        if (!await _saveRecords(shop, [s], const [], base: op.row['base'] as String?)) await _saveSaleOld(shop, s);
      case 'records':
        List<Map<String, Object?>> l(String k) => [for (final x in op.row[k] as List) (x as Map).cast()];
        final sales = [for (final x in l('sales')) Sale.fromJson(x)];
        final purchases = [for (final x in l('purchases')) {...x, 'shop_id': shop}];
        if (!await _saveRecords(shop, sales, purchases, base: 'new')) {
          for (final s in sales) {
            await _saveSaleOld(shop, s);
          }
          if (purchases.isNotEmpty) await db.from('purchases').upsert(purchases);
        }
      case 'customer_delete':
        final id = op.row['id'] as String;
        try {
          await db.rpc('delete_customer', params: {'p_shop': shop, 'p_id': id});
        } on sb.PostgrestException catch (e) {
          if (e.code != 'PGRST202') rethrow;
          for (final c in op.row['children'] as List) {
            await db.from((c as Map)['table'] as String).delete().eq('id', c['id'] as String).eq('shop_id', shop);
          }
          await db.from('customers').delete().eq('id', id).eq('shop_id', shop);
        }
      case 'upsert':
        try {
          await db.from(op.table).upsert(row);
        } on sb.PostgrestException catch (e) {
          // v150 workshop columns on a server without them (SQL not pasted
          // yet): send the row without them when no balance changes;
          // otherwise the op is parked (PGRST204 is a rejection below).
          final old = e.code == 'PGRST204' && (op.table == 'workshops' || op.table == 'workshop_moves')
              ? workshopRowForOldServer(row)
              // v197 order columns (the Saudi base's delivery and repair gold):
              // dropped when empty, otherwise the op is parked.
              : e.code == 'PGRST204' && op.table == 'shop_orders'
              ? ShopOrder.rowForOldServer(row)
              // Same for the drawer a purchase or expense was paid from (v167).
              : e.code == 'PGRST204' ? PaidBy.rowForOldServer(row) : null;
          if (old == null) rethrow;
          await db.from(op.table).upsert(old);
        }
      case 'upsert_pk':
        await db.from(op.table).upsert(row, onConflict: 'shop_id,karat');
      // Written once: sent again after a lost answer, it is already there.
      case 'insert':
        await db.from(op.table).upsert(row, ignoreDuplicates: true);
      case 'branch_stock':
        await db.from(op.table).upsert(row, onConflict: 'branch_id,karat');
      case 'receive':
        await db.rpc('receive_transfer', params: {'p_id': op.row['id']});
      case 'piece_sold':
        await db.rpc('mark_piece_sold', params: {'p_piece': op.row['id'], 'p_sale': op.row['sale_id']});
      case 'photo':
        final path = op.row['path'] as String;
        final bytes = await b.local.pieces.photos?.local(path);
        if (bytes == null) return; // nothing left on this device to send
        await db.storage.from(PiecePhotos.bucket).uploadBinary('$shop/$path', bytes, fileOptions: sb.FileOptions(contentType: PiecePhotos.typeOf(path), upsert: true));
        await b.local.pieces.photos?.sent(path);
      case 'photo_delete':
        final path = op.row['path'] as String;
        await db.storage.from(PiecePhotos.bucket).remove(['$shop/$path']);
        await b.local.pieces.photos?.forget(path);
      case 'delete':
        await db.from(op.table).delete().eq('id', op.row['id'] as String).eq('shop_id', shop);
      case 'settings':
        await db.from('shop_settings').upsert([
          for (final e in op.row.entries) {'shop_id': shop, 'key': e.key, 'value': e.value},
        ], onConflict: 'shop_id,key');
    }
  }

  /// Where the last complete pull stood (v169, `sync_changes`), and for whom.
  ({int rev, String scope, String key, DateTime at})? _mark;

  /// Tools with tables of their own that [pull] reads only while they are open.
  static const _readBy = [Features.vip, Features.opportunity, Features.showcase, Features.album, Features.priceScreen, Features.branches];

  /// However quiet the server says it is, everything is read again after this.
  static const fullPullEvery = Duration(hours: 6);

  /// Rows that changed on the server since [since] (null: only where it stands
  /// now). Null when this server has no `sync_changes` yet.
  Future<Map<String, Object?>?> _changes(int? since) async {
    try {
      final r = await b.client.rpc('sync_changes', params: {'p_shop': b.shopId!, 'p_since': since});
      return r is Map ? r.cast<String, Object?>() : null;
    } on sb.PostgrestException catch (e) {
      if (e.code == 'PGRST202') return null;
      rethrow;
    }
  }

  /// Brings the cache to the server's rows (rows with queued writes are kept
  /// local). [changesOnly] reads just what changed since the last pull when the
  /// server can tell; everything otherwise.
  Future<void> pull({bool changesOnly = false}) async {
    final db = b.client, shop = b.shopId!, l = b.local, epoch = b._epoch;
    List<Map<String, Object?>> live(List<Map<String, Object?>> rows) => b._epoch == epoch ? rows : throw StateError('signed out');
    final dirty = {for (final o in b.queue.mine) ...o.ids};
    // The role too: it decides which tables are read below.
    // So do the tools the server knows and has open: one that opens is read whole.
    final key = '$epoch $shop ${db.auth.currentUser?.id} ${l.role?.key} ${[for (final f in _readBy) if ((l.features.known?.contains(f) ?? false) && l.features.isOpen(f)) f]}';

    var from = _mark;
    if (!changesOnly || from?.key != key || DateTime.now().difference(from!.at).abs() > fullPullEvery) from = _mark = null;
    // Asked before reading the rows, so a change meanwhile is seen next time.
    final ch = await _changes(from?.rev);
    live(const []);
    // The hub opened or closed a tool: show it now, not at the next recheck.
    if (HomeShop.saudi && ch != null && from != null && ch['scope'] != from.scope) unawaited(b.refreshFeatures());
    if (ch == null || ch['full'] == true || ch['scope'] != from?.scope) from = null;
    final delta = from != null;
    if (!delta) _mark = null; // until this pull is complete
    final tracked = {if (delta) for (final t in ch!['tables'] as List) '$t'};
    final ids = <String, Set<String>>{
      if (delta)
        for (final e in (ch!['ids'] as Map).entries) '${e.key}': {for (final x in e.value as List) '$x'},
    };
    // Read [t] whole, or only its changed rows?
    bool whole(String t) => !tracked.contains(t);
    bool quiet(String t) => !whole(t) && !ids.containsKey(t);
    var touched = !delta, missed = false;

    // Saudi app (2026-12-26): the tables are asked for together. One after the
    // other took 5 to 6 seconds on his phone (17 questions, ~0.2 s each); the
    // answers are still put in place in the same order as before.
    final asked = <String, Future<List<Map<String, Object?>>>>{};
    Future<List<Map<String, Object?>>> read(String t, Future<List<Map<String, Object?>>> Function() f) => asked.remove(t) ?? f();

    // Every row, in pages by id (see [fetchAllRows]).
    Future<List<Map<String, Object?>>> q(String t) async => live(await fetchAllRows((after, limit) async {
          var f = db.from(t).select().eq('shop_id', shop);
          if (after != null) f = f.gt('id', after);
          return [for (final r in await f.order('id', ascending: true).limit(limit)) r.cast<String, Object?>()];
        }));
    Future<List<Map<String, Object?>>> some(String t, Set<String> want, {String column = 'id'}) async {
      final all = want.toList(), rows = <Map<String, Object?>>[];
      for (var i = 0; i < all.length; i += 100) {
        final r = await db.from(t).select().eq('shop_id', shop).inFilter(column, all.sublist(i, min(i + 100, all.length)));
        rows.addAll([for (final x in r) x.cast<String, Object?>()]);
      }
      return live(rows);
    }

    // Keyed by (shop, karat) / (shop, key): no id column, a handful of rows.
    Future<List<Map<String, Object?>>> few(String t) async =>
        live([for (final r in await db.from(t).select().eq('shop_id', shop)) r.cast<String, Object?>()]);

    void replace<T>(Map<String, T> table, List<Map<String, Object?>> rows, T Function(Map<String, Object?>) f, String Function(T) id, {Set<String>? only}) {
      final keep = {for (final e in table.entries) if (dirty.contains(e.key)) e.key: e.value};
      // A changed row that did not come back is gone, or not ours to see.
      only == null ? table.clear() : table.removeWhere((k, _) => only.contains(k));
      table
        // A row with a waiting write shows this device's state, also when that
        // is «deleted».
        ..addAll({for (final x in rows.map(f)) if (!dirty.contains(id(x))) id(x): x})
        ..addAll(keep);
    }

    Future<void> table<T>(String t, Map<String, T> into, T Function(Map<String, Object?>) f, String Function(T) id, {bool Function(Map<String, Object?>)? kept}) async {
      if (quiet(t)) return;
      final only = whole(t) ? null : ids[t]!;
      final rows = await read(t, () => only == null ? q(t) : some(t, only));
      replace(into, kept == null ? rows : [for (final r in rows) if (kept(r)) r], f, id, only: only);
      touched = true;
    }

    // Tools (v147, v160): a server without their tables (SQL not applied yet)
    // must not break the sync of everything else.
    Future<void> tool(Future<void> Function() f) async {
      try {
        await f();
      } on sb.PostgrestException catch (_) {
        // The next pull asks for it again, also when only changes are read.
        missed = true;
      }
    }

    // The owner's diamond records, where the server has them and they are open.
    bool mine(String key) => l.role == Role.owner && (l.features.known?.contains(key) ?? false) && l.features.isOpen(key);
    final branched = HomeShop.saudi && l.role != null && (l.features.known?.contains(Features.branches) ?? false) && l.features.isOpen(Features.branches);
    if (HomeShop.saudi) {
      final all = l.role?.canSeeAllSales ?? false;
      for (final t in [
        'sale_payments', 'sales', 'customers', 'members', //
        if (all) ...['purchases', 'expenses', 'cash_closes', 'debt_payments', 'customer_debts', 'scrap_purchases', 'workshops', 'shop_orders', 'workshop_moves'],
        'display_pieces', 'sale_drafts',
        if (mine(Features.vip)) 'customer_occasions',
        if (mine(Features.opportunity)) 'price_targets',
        if (mine(Features.showcase) || mine(Features.album) || mine(Features.priceScreen)) 'show_links',
        if (branched) ...BranchStore.tables,
      ]) {
        if (whole(t)) asked[t] = q(t);
      }
      // Payments are read with their sales, whole or not at all.
      if (asked.containsKey('sales') != asked.containsKey('sale_payments')) {
        asked['sales'] ??= q('sales');
        asked['sale_payments'] ??= q('sale_payments');
      }
      for (final t in [if (all) 'stock_opening', 'shop_settings']) {
        if (!quiet(t)) asked[t] = few(t);
      }
      // A failure shows where the answer is used.
      for (final f in asked.values) {
        f.ignore();
      }
    }
    final prices = HomeShop.saudi && !quiet('price_snapshots') ? _snapshots() : null;
    prices?.ignore();

    if (whole('sales') || whole('sale_payments') || !quiet('sales')) {
      final only = whole('sales') || whole('sale_payments') ? null : ids['sales']!;
      final pays = <String, List<Map<String, Object?>>>{};
      for (final p in await read('sale_payments', () => only == null ? q('sale_payments') : some('sale_payments', only, column: 'sale_id'))) {
        (pays[p['sale_id'] as String] ??= []).add(p);
      }
      final sales = await read('sales', () => only == null ? q('sales') : some('sales', only));
      b.saleBase
        ..removeWhere((id, _) => !dirty.contains(id) && (only?.contains(id) ?? true))
        ..addAll({for (final r in sales) if (!dirty.contains(r['id'])) r['id'] as String: '${r['updated_at'] ?? ''}'});
      replace(l.salesT, sales, (r) => Sale.fromRow(r, pays[r['id']] ?? const []), (s) => s.id, only: only);
      touched = true;
    }
    if (l.role?.canSeeAllSales ?? false) {
      await table('purchases', l.purchasesT, Purchase.fromRow, (p) => p.id);
      await table('expenses', l.expensesT, Expense.fromRow, (e) => e.id);
      await table('cash_closes', l.closesT, CashClose.fromRow, (c) => c.id);
      await table('debt_payments', l.debtPaymentsT, DebtPayment.fromRow, (d) => d.id);
      await table('customer_debts', l.customerDebtsT, CustomerDebt.fromRow, (d) => d.id);
      if (!quiet('stock_opening')) {
        final opening = await read('stock_opening', () => few('stock_opening'));
        l.openingT.updateAll((_, _) => 0);
        for (final r in opening) {
          l.openingT[(r['karat'] as num).toInt()] = numOr0(r['grams']);
        }
        touched = true;
      }
      await tool(() => table('scrap_purchases', l.scrapT, ScrapPurchase.fromRow, (x) => x.id));
      await tool(() => table('workshops', l.workshopsT, Workshop.fromRow, (x) => x.id));
      await tool(() => table('shop_orders', l.ordersT, ShopOrder.fromRow, (x) => x.id));
      await tool(() => table('workshop_moves', l.workshopMovesT, WorkshopMove.fromRow, (x) => x.id));
    }
    if (HomeShop.saudi) {
      // Deleted ones stay on the server, marked.
      await tool(() => table('display_pieces', l.pieces.piecesT, ShopPiece.fromRow, (x) => x.id, kept: (r) => r['deleted_at'] == null));
      await tool(() => table('sale_drafts', l.drafts.draftsT, DraftRow.fromRow, (x) => x.id, kept: (r) => r['deleted_at'] == null));
      if (mine(Features.vip)) await tool(() => table('customer_occasions', l.diamond.occasionsT, Occasion.fromRow, (x) => x.id));
      if (mine(Features.opportunity)) await tool(() => table('price_targets', l.diamond.targetsT, PriceTarget.fromRow, (x) => x.id));
      if (mine(Features.showcase) || mine(Features.album) || mine(Features.priceScreen)) await tool(() => table('show_links', l.diamond.linksT, ShowLink.fromRow, (x) => x.id));
    }
    if (l.branches case final s? when branched) {
      for (final t in BranchStore.tables) {
        // Keyed by branch and karat, a handful of rows: always read whole.
        if (t == 'branch_stock') {
          if (quiet(t) || b.queue.mine.any((o) => o.table == t)) continue;
          await tool(() async {
            final rows = await read(t, () => q(t));
            s.rows[t]!
              ..clear()
              ..addAll({for (final r in rows) BranchStore.keyOf(t, r): r});
            touched = true;
          });
          continue;
        }
        await tool(() => table(t, s.rows[t]!, (r) => r, (r) => '${r['id']}'));
      }
    }
    await table('customers', l.customersT, Customer.fromRow, (c) => c.id);
    await table('members', l.membersT, Member.fromRow, (m) => m.id);
    if (!quiet('shop_settings')) {
      final kv = {for (final r in await read('shop_settings', () => few('shop_settings'))) r['key'] as String: r['value']};
      if (kv.isNotEmpty && !b.queue.mine.any((o) => o.table == 'shop_settings')) l.settingsV = ShopSettings.fromKv(kv);
      touched = true;
    }
    if (!quiet('price_snapshots')) {
      await pullPrices(notify: false, rows: prices);
      touched = true;
    }
    live(const []);
    if (ch != null && !missed) {
      _mark = (rev: (ch['rev'] as num).toInt(), scope: '${ch['scope']}', key: key, at: from?.at ?? DateTime.now());
    }
    if (!touched) return;
    l.branches?.rebuild(); // after the members: names of who sent what
    l.changed();
    b.scheduleSave();
  }

  /// Latest price snapshots only (after a server-side fetch, see [SupabaseBackend.serverPrices]).
  Future<void> pullPrices({bool notify = true, Future<List<Map<String, dynamic>>>? rows}) async {
    final l = b.local;
    final snaps = await (rows ?? _snapshots());
    l.snapshotsT
      ..clear()
      ..addAll([
        for (final r in snaps)
          // Only prices of the market of now (the Saudi base app: Syrian ones
          // in the Syrian market, the world price in the Saudi one).
          if (!HomeShop.saudi || AppMarket.takes('${r['source']}')) PriceSnapshot.fromRow(r.cast()),
      ]);
    if (notify) {
      l.changed();
      b.scheduleSave();
    }
  }

  Future<List<Map<String, dynamic>>> _snapshots() {
    var q = b.client.from('price_snapshots').select().eq('shop_id', b.shopId!);
    if (HomeShop.saudi) q = AppMarket.saudi ? q.not('source', 'in', '(sp_today,telegram)') : q.not('source', 'in', '(world,telegram)');
    return q.order('taken_at', ascending: false).limit(20);
  }

  void dispose() => _timer.cancel();
}

/// Supabase auth: e-mail/password and Google OAuth; membership decides access.
class SupabaseAuthService implements AuthService {
  SupabaseAuthService(this.b) {
    _sub = b.client.auth.onAuthStateChange.listen((e) {
      if (e.event == sb.AuthChangeEvent.signedIn || e.event == sb.AuthChangeEvent.tokenRefreshed || e.event == sb.AuthChangeEvent.mfaChallengeVerified) {
        unawaited(_resolve());
      } else if (e.event == sb.AuthChangeEvent.signedOut) {
        b.local.auth.publish(const AuthState.signedOut());
      }
    });
  }
  final SupabaseBackend b;
  late final StreamSubscription<sb.AuthState> _sub;
  Completer<AppUser>? _oauth;

  @override
  AuthState get current => b.local.auth.current;
  @override
  Stream<AuthState> watch() => b.local.auth.watch();

  /// Startup: restore the saved session (persisted by supabase_flutter).
  Future<void> restore() async {
    b.local.auth.publish(const AuthState.unknown());
    if (b.client.auth.currentSession == null) {
      b.local.auth.publish(const AuthState.signedOut());
      return;
    }
    await _resolve();
  }

  /// [restore] while the splash shows; the splash never stays for good.
  Future<void> restoreInBackground() async {
    try {
      await restore();
    } catch (e, st) {
      if (b.local.auth.current.status == AuthStatus.unknown) b.local.auth.publish(const AuthState.signedOut());
      FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st, library: 'sign-in'));
    }
  }

  /// Re-checks membership, block and license with the server (app resume,
  /// «بانتظار الموافقة» → «تحديث»).
  @override
  Future<void> recheck() async {
    if (b.client.auth.currentSession != null) await _resolve();
  }

  /// Asks the server who this user is (`access_status`: developer flag,
  /// member row incl. developer block, shop license). Offline → the cached
  /// member row and developer flag.
  Future<AppUser?> _resolve() async {
    final u = b.client.auth.currentUser;
    if (u == null) return null;
    await b._adoptUser(u.id);
    unawaited(b.checkHub());
    // Saudi app: everything the opening needs is asked for together, not one
    // after the other (each question is a trip of ~0.2 s from his phone).
    Future<Object?> ask(String fn) async {
      try {
        return await b.client.rpc(fn);
      } catch (_) {
        return null;
      }
    }

    final ping = HomeShop.saudi ? ask('device_ping') : null;
    final registered = HomeShop.saudi ? b.registerClient() : null;
    final access = HomeShop.saudi ? b.client.rpc('access_status').then<Object?>((r) => r) : null;
    access?.ignore();
    var features = HomeShop.saudi ? ask('my_features') : null;
    final news = HomeShop.saudi ? ask('my_whats_new') : null;
    // «تسجيل الخروج من كل الأجهزة» (v170); offline or an older server: stay.
    try {
      if (await (ping ?? b.client.rpc('device_ping')) == false) {
        await signOut();
        return null;
      }
    } catch (_) {}
    if (registered == null) await b.registerClient();
    AccessStatus? acc;
    try {
      final r = await (access ?? b.client.rpc('access_status'));
      acc = AccessStatus.fromJson((r as Map).cast());
      if (acc.deviceState == 'unregistered') {
        // The server lost (or never got) this session's device: send it again.
        await registered;
        await b.registerDevice();
        if (features != null) features = ask('my_features');
        acc = AccessStatus.fromJson((await b.client.rpc('access_status') as Map).cast());
      }
    } catch (_) {}
    if (await _needsCode(ask: acc != null && !acc.developer && acc.member == null)) {
      final next = AuthState(AuthStatus.needsCode, email: u.email);
      if (!b.local.auth.current.sameAs(next)) b.local.auth.publish(next);
      _oauth?.completeError(const AuthException(AuthErrorKind.pendingApproval));
      _oauth = null;
      return null;
    }
    Member? m;
    var dev = false;
    String? shut; // why the account or device is shut (null = open)
    var shutReason = '';
    var today = b.local.clock.today();
    if (acc != null) {
      today = acc.today ?? today;
      dev = acc.developer;
      m = acc.member;
      if (m != null) {
        b.shopId = acc.shopId;
        await b.license.remember(acc.license);
        await b.lock.setGrace(acc.lockGraceUntil);
      }
      // Developer's seasonal theme: the member's shop, or (developer without
      // a shop) the app's shop; null ends it on this device.
      await b.themes.setActive(acc.activeTheme);
      // «الدعم الفني»: same shop rule as the theme; false hides the numbers
      // from the developer account.
      await b.support.set(acc.supportNumbersVisible);
      // «مفاتيح الأدوات» (v145): servers without it answer an error → the
      // last answer stays (nothing open by default).
      try {
        await b.local.features.apply(await (features ?? b.client.rpc('my_features')), now: b.local.clock.now());
      } catch (_) {}
      // «شو الجديد»: same rule (servers without it → the last answer stays).
      try {
        await b.local.whatsNew.apply(await (news ?? b.client.rpc('my_whats_new')));
      } catch (_) {}
      await b.lock.markVerified();
      if (!dev && m != null && (m.blockedByDeveloper || acc.deviceState != 'ok')) {
        shut = acc.deviceState;
        // The server repeats the state as a member block for older apps.
        shutReason = switch (shut) {
          'ok' => m.blockedReason,
          'blocked' => deviceBlockReason(m.blockedReason),
          _ => '',
        };
      }
      // Kept, so going offline doesn't reopen a shut app from its cache.
      await b.store.write('access', jsonEncode({'user': u.id, 'developer': dev, 'shut': ?shut, 'reason': shutReason}));
    } else {
      m = b.local.membersT.values.where((x) => x.userId == u.id && (x.active || x.blockedByDeveloper)).firstOrNull;
      final raw = await b.store.read('access');
      if (raw != null) {
        final j = (jsonDecode(raw) as Map).cast<String, Object?>();
        dev = j['user'] == u.id && j['developer'] == true;
        if (j['user'] == u.id) {
          shut = j['shut'] as String?;
          shutReason = (j['reason'] as String?) ?? '';
        }
      }
    }
    // The record of the sign-in decides nothing here.
    HomeShop.saudi ? unawaited(_logSignIn(u, shut)) : await _logSignIn(u, shut);

    final email = u.email ?? m?.email ?? '';
    AuthState next;
    AppUser? user;
    if (shut != null) {
      next = AuthState(AuthStatus.blocked, email: email, reason: shutReason, deviceState: shut);
    } else if (m != null && m.blockedByDeveloper) {
      next = AuthState(AuthStatus.blocked, email: email, reason: m.blockedReason);
    } else if (m != null && m.active && m.expiredOn(today) && !dev) {
      next = AuthState(AuthStatus.expired, email: email);
    } else if (m != null && m.active) {
      b.local.membersT[m.id] = m;
      user = AppUser(id: u.id, email: email, role: m.role, name: m.displayName, memberId: m.id, isDeveloper: dev);
      next = AuthState(AuthStatus.signedIn, user: user);
    } else if (dev) {
      user = AppUser(id: u.id, email: email, role: Role.viewer, isDeveloper: true);
      next = AuthState(AuthStatus.developer, user: user);
    } else {
      next = AuthState(AuthStatus.notMember, email: u.email, joinShop: acc?.joinShop, joinRejected: acc?.joinRejected ?? false, rejected: acc?.rejected ?? false);
    }
    if (!b.local.auth.current.sameAs(next)) b.local.auth.publish(next);
    if (user == null) {
      _oauth?.completeError(AuthException(switch (next.status) {
        AuthStatus.blocked when !next.deviceShut => AuthErrorKind.blocked,
        AuthStatus.expired => AuthErrorKind.expired,
        _ => AuthErrorKind.pendingApproval,
      }));
      _oauth = null;
      return null;
    }
    _oauth?.complete(user);
    _oauth = null;
    if (next.status == AuthStatus.signedIn) unawaited(b.engine.syncNow());
    return user;
  }

  /// The account turned on a second sign-in code and this session has not
  /// passed it. The server refuses such a session's developer rights (v161);
  /// [ask] also asks it for codes turned on after this session began.
  Future<bool> _needsCode({bool ask = false}) async {
    final auth = b.client.auth;
    final level = auth.mfa.getAuthenticatorAssuranceLevel();
    if (level.currentLevel == sb.AuthenticatorAssuranceLevels.aal2) return false;
    if (level.nextLevel == sb.AuthenticatorAssuranceLevels.aal2) return true;
    if (!ask) return false;
    try {
      return _codes((await auth.getUser()).user).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static List<sb.Factor> _codes(sb.User? u) => [
    for (final f in u?.factors ?? const <sb.Factor>[])
      if (f.factorType == sb.FactorType.totp && f.status == sb.FactorStatus.verified) f,
  ];

  /// Each phone has its own code, so every one of the account's is tried.
  @override
  Future<void> verifyCode(String code) async {
    final auth = b.client.auth;
    try {
      for (final f in _codes((await auth.getUser()).user)) {
        try {
          await auth.mfa.challengeAndVerify(factorId: f.id, code: code.trim());
          await _resolve();
          return;
        } on sb.AuthException catch (e) {
          if (e.code != 'mfa_verification_failed') rethrow;
        }
      }
    } on sb.AuthRetryableFetchException {
      throw const AuthException(AuthErrorKind.network);
    } on sb.AuthException catch (e) {
      throw AuthException(AuthErrorKind.other, e.statusCode == '429' ? tr('محاولات كثيرة، انتظر قليلاً ثم حاول مرة أخرى') : '');
    } catch (_) {
      throw const AuthException(AuthErrorKind.network);
    }
    throw const AuthException(AuthErrorKind.wrongCode);
  }

  final _logged = <String>{};

  /// Records each real sign-in once (keyed by Supabase's `last_sign_in_at`,
  /// which a restored or refreshed session keeps). The server decides the
  /// outcome (success / not a member / blocked / license).
  /// A device let in after waiting is recorded again, as a success.
  Future<void> _logSignIn(sb.User u, String? shut) async {
    final key = '${u.id}|${u.lastSignInAt ?? ''}${shut == null ? '' : '|$shut'}';
    if (_logged.contains(key) || await b.store.read('auth_logged') == key) return;
    _logged.add(key);
    try {
      final provider = '${u.appMetadata['provider'] ?? 'email'}';
      await b.client.rpc('log_auth_event', params: {
        'p_provider': provider == 'google' || provider == 'email' ? provider : 'other',
        'p_platform': kIsWeb ? 'web' : Platform.operatingSystem,
        'p_device': kIsWeb ? 'web' : Platform.operatingSystemVersion,
        'p_app_version': b.appVersion,
      });
      await b.store.write('auth_logged', key);
    } catch (_) {
      _logged.remove(key); // offline: retried on the next check
    }
  }

  @override
  Future<AppUser> signInWithEmail(String email, String password) async {
    try {
      await b.client.auth.signInWithPassword(email: email.trim(), password: password);
    } on sb.AuthException catch (e) {
      final code = e.code ?? '';
      if (code == 'email_not_confirmed') throw const AuthException(AuthErrorKind.emailNotConfirmed);
      if (code == 'invalid_credentials') {
        throw const AuthException(AuthErrorKind.wrongPassword);
      }
      throw AuthException(AuthErrorKind.other, e.message);
    } catch (e) {
      throw const AuthException(AuthErrorKind.network);
    }
    await b.lock.markVerified(); // the auth server answered
    final u = await _resolve();
    if (u == null) {
      // No shop yet: keep the session, the «بانتظار الموافقة» screen shows
      // (the developer or the owner of an invite code approves it).
      // Same for a device the server shut: its own screen says why.
      if (current.status == AuthStatus.notMember || current.status == AuthStatus.needsCode || current.deviceShut) throw const AuthException(AuthErrorKind.pendingApproval);
      final kind = switch (current.status) {
        AuthStatus.blocked => AuthErrorKind.blocked,
        AuthStatus.expired => AuthErrorKind.expired,
        _ => AuthErrorKind.unknownEmail,
      };
      await b.client.auth.signOut();
      throw AuthException(kind);
    }
    if (current.status == AuthStatus.signedIn) unawaited(_logAuth('login'));
    return u;
  }

  /// Redirect URL registered in Supabase → Authentication → URL Configuration.
  static const oauthRedirect = String.fromEnvironment('OAUTH_REDIRECT', defaultValue: 'app.goldshop://login-callback');

  @override
  Future<AppUser> signInWithGoogle() async {
    _oauth = Completer<AppUser>();
    try {
      final ok = await b.client.auth.signInWithOAuth(sb.OAuthProvider.google, redirectTo: oauthRedirect, authScreenLaunchMode: sb.LaunchMode.externalApplication);
      if (!ok) throw const AuthException(AuthErrorKind.cancelled);
    } on sb.AuthException catch (e) {
      _oauth = null;
      throw AuthException(e.message.contains('provider is not enabled') ? AuthErrorKind.notConfigured : AuthErrorKind.other, e.message);
    }
    return _oauth!.future.timeout(const Duration(minutes: 5), onTimeout: () => throw const AuthException(AuthErrorKind.cancelled));
  }

  Future<void> _logAuth(String action) async {
    try {
      await b.client.from('activity_log').insert({
        'shop_id': b.shopId,
        'user_id': b.client.auth.currentUser?.id,
        'email': b.client.auth.currentUser?.email,
        'action': action,
      });
    } catch (_) {}
  }

  @override
  Future<bool> signUpWithEmail(String email, String password) async {
    try {
      final r = await b.client.auth.signUp(email: email.trim(), password: password, emailRedirectTo: _confirmUrl);
      if (r.session == null) return true; // confirmation e-mail sent
      // Confirmation disabled: a session exists. _resolve() runs on signedIn.
      return false;
    } on sb.AuthException catch (e) {
      throw AuthException(AuthErrorKind.other, switch (e.code) {
        'weak_password' => tr('كلمة السر ضعيفة (6 أحرف على الأقل)'),
        // The auth server refuses test domains (.demo, .test, example.com…).
        'email_address_invalid' => tr('هذا الإيميل غير مقبول، اكتب إيميلاً حقيقياً (مثل gmail.com)'),
        'user_already_exists' || 'email_exists' => tr('هذا الإيميل عنده حساب، اضغط «عندي حساب» وادخل'),
        _ => e.message,
      });
    } catch (_) {
      throw const AuthException(AuthErrorKind.network);
    }
  }

  @override
  Future<void> resetPassword(String email) async {
    try {
      await b.client.auth.resetPasswordForEmail(email.trim(), redirectTo: _resetUrl);
    } on sb.AuthException catch (e) {
      throw AuthException(AuthErrorKind.other, e.message);
    } catch (_) {
      throw const AuthException(AuthErrorKind.network);
    }
  }

  @override
  Future<void> changePassword(String newPassword) => _updateUser(sb.UserAttributes(password: newPassword));

  @override
  Future<void> changeEmail(String newEmail) => _updateUser(sb.UserAttributes(email: newEmail.trim()));

  Future<void> _updateUser(sb.UserAttributes a) async {
    try {
      await b.client.auth.updateUser(a);
    } on sb.AuthException catch (e) {
      throw AuthException(AuthErrorKind.other, e.message);
    } catch (_) {
      throw const AuthException(AuthErrorKind.network);
    }
  }

  @override
  Future<void> signOut() async {
    // What is still waiting goes out under its own account first.
    try {
      if (b.queue.pending > 0) await b.engine.syncNow().timeout(const Duration(seconds: 8));
    } catch (_) {}
    await _logAuth('logout');
    // v199: the developer's visit ends with his sign-out (nothing for others).
    if (HomeShop.saudi) await SupabaseSupportConsent(b.client).end().timeout(const Duration(seconds: 4), onTimeout: () {});
    try {
      await b.client.auth.signOut(scope: sb.SignOutScope.local);
    } catch (_) {}
    b.local.auth.publish(const AuthState.signedOut());
    await b.clearDevice();
  }

  void dispose() => _sub.cancel();
}

/// The server refused a write from this build (SQLSTATE GS426).
bool isUpdateRequired(Object e) => e is sb.PostgrestException && e.code == 'GS426';

/// `session_id` claim of a Supabase access token (null if unreadable).
String? sessionIdOf(String jwt) {
  try {
    final parts = jwt.split('.');
    if (parts.length < 2) return null;
    final m = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map;
    return m['session_id'] as String?;
  } catch (_) {
    return null;
  }
}

/// Owner invite codes / join requests (`owner_*`, `redeem_invite` RPCs).
class SupabaseInvitesRepository implements InvitesRepository {
  SupabaseInvitesRepository(this.b);
  final SupabaseBackend b;

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on sb.PostgrestException catch (e) {
      if (isUpdateRequired(e)) await b.lock.markUpdateRequired();
      if (isStaffLimitMessage(e.message)) throw staffLimitError(b.local.features.staffLimit);
      throw switch (e.code) {
        '42501' => DataException.permission,
        '23505' => const DataException('conflict', 'أنت مضاف إلى محل من قبل'),
        'P0002' => const DataException('invalid_code', 'رمز الدعوة خاطئ أو منتهٍ'),
        'GS426' => const DataException('update', 'يجب تحديث التطبيق'),
        _ => DataException('server', e.message),
      };
    } on DataException {
      rethrow;
    } catch (_) {
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  String get _shop => b.shopId ?? (throw DataException.permission);

  @override
  Future<String> create() async {
    await b.registerClient();
    for (var i = 0; ; i++) {
      final code = newInviteCode();
      try {
        await _call(() => b.client.rpc('owner_create_invite', params: {'p_shop': _shop, 'p_code': code}));
        return code;
      } on DataException catch (e) {
        if (e.code != 'conflict' || i >= 4) rethrow; // code taken: try another
      }
    }
  }

  @override
  Future<List<JoinRequest>> requests() => _call(() async {
    final r = await b.client.rpc('owner_join_requests', params: {'p_shop': _shop});
    return [for (final x in (r as List? ?? const [])) JoinRequest.fromJson((x as Map).cast())];
  });

  @override
  Future<void> approve(String userId, Role role, {String? accessUntil}) => _call(() async {
    await b.registerClient();
    await b.client.rpc('owner_approve_request', params: {'p_shop': _shop, 'p_user': userId, 'p_role': role.key, 'p_access_until': accessUntil});
    await b.engine.pull();
  });

  @override
  Future<void> reject(String userId) => _call(() => b.client.rpc('owner_reject_request', params: {'p_shop': _shop, 'p_user': userId}));

  @override
  Future<List<UnconfirmedStaff>> unconfirmed() => _call(() async {
    final r = await b.client.rpc('owner_unconfirmed_accounts', params: {'p_shop': _shop});
    return [for (final x in (r as List? ?? const [])) UnconfirmedStaff.fromJson((x as Map).cast())];
  });

  @override
  Future<void> confirmAccount(String userId, Role role, {String? accessUntil}) async {
    try {
      await _call(() async {
        await b.registerClient();
        await b.client.rpc('owner_confirm_account', params: {'p_shop': _shop, 'p_user': userId, 'p_role': role.key, 'p_access_until': accessUntil});
        await b.engine.pull();
      });
    } on DataException catch (e) {
      // P0002 here = the account confirmed itself or joined elsewhere meanwhile.
      if (e.code == 'invalid_code') throw const DataException('not_found', 'الحساب لم يعد بانتظار التأكيد');
      rethrow;
    }
  }

  @override
  Future<String> redeem(String code) => _call(() async {
    final r = await b.client.rpc('redeem_invite', params: {'p_code': code.trim().toUpperCase()});
    await b.auth.recheck();
    return ((r as Map)['shop_name'] as String?) ?? '';
  });
}

/// «الدعم الفني» (`owner_set_support_access`): owner only, online only.
class SupabaseSupportAccess implements SupportAccessService {
  SupabaseSupportAccess(this.b);
  final SupabaseBackend b;

  @override
  Stream<bool> watch() => b.support.watch();

  @override
  bool get visible => b.support.visible;

  @override
  Future<void> setVisible(bool visible) async {
    final u = b.local.auth.current.user;
    final shop = b.shopId;
    if (u == null || u.isDeveloper || u.role != Role.owner || shop == null) throw DataException.permission;
    try {
      final r = await b.client.rpc('owner_set_support_access', params: {'p_shop': shop, 'p_visible': visible});
      await b.support.set(r is bool ? r : visible);
    } on sb.PostgrestException catch (e) {
      throw e.code == '42501' ? DataException.permission : DataException('server', e.message);
    } catch (e) {
      if (e is DataException) rethrow;
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }
}

/// Server space (`storage_status` / `storage_prune` / `storage_reset`, v141):
/// owner or developer, online only.
class SupabaseStorageService implements StorageService {
  SupabaseStorageService(this.b);
  final SupabaseBackend b;

  String _shop() {
    final u = b.local.auth.current.user;
    final shop = b.shopId;
    if (u == null || shop == null || !(u.isDeveloper || u.role == Role.owner)) throw DataException.permission;
    return shop;
  }

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on sb.PostgrestException catch (e) {
      throw e.code == '42501' ? DataException.permission : DataException('server', e.message);
    } catch (e) {
      if (e is DataException) rethrow;
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  static int _total(Object? r) => r is Map ? ((r['total'] as num?)?.toInt() ?? 0) : 0;

  @override
  Future<StorageStatus> status() => _call(() async {
        final r = await b.client.rpc('storage_status', params: {'p_shop': _shop()});
        return StorageStatus.fromJson((r as Map).cast<String, Object?>());
      });

  @override
  Future<int> prune({required int keepDays}) => _call(() async {
        final r = await b.client.rpc('storage_prune', params: {'p_shop': _shop(), 'p_keep_days': keepDays});
        await b.engine.syncNow();
        return _total(r);
      });

  @override
  Future<int> reset() => _call(() async {
        final shop = _shop();
        // Writes still waiting on this device go up first (then the reset
        // removes them too), so nothing old comes back after the reset.
        await b.engine.syncNow();
        if (b.queue.pending > 0) {
          throw const DataException('pending', 'توجد عمليات لم تُرفع إلى الخادم بعد. اتصل بالإنترنت وأعد المحاولة');
        }
        final r = await b.client.rpc('storage_reset', params: {'p_shop': shop, 'p_confirm': storageResetWord});
        await b.engine.pull(); // the cache follows the (now empty) server
        return _total(r);
      });
}

/// «فعّل الإشعارات»: the browser's permission + token on the shop server.
class SupabasePush implements PushService {
  SupabasePush(this.b);
  final SupabaseBackend b;
  @override
  String get permission => webPushPermission();
  @override
  Future<bool> enable() => b.registerPush(ask: true);
}

/// «راسل الدعم» through `support_thread` / `support_send` (v142), and
/// `support_write` / `support_peek` (v182). The server decides whose
/// conversation it is: the owner's, or the employee's own.
class SupabaseSupportChat implements SupportChatService {
  SupabaseSupportChat(this.b);
  final SupabaseBackend b;

  String _shop() {
    final u = b.local.auth.current.user;
    final shop = b.shopId;
    if (u == null || shop == null || u.isDeveloper) throw DataException.permission;
    return shop;
  }

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on sb.PostgrestException catch (e) {
      throw switch (e.code) {
        '42501' => DataException.permission,
        '54000' => const DataException('rate', 'أرسلت رسائل كثيرة، حاول بعد قليل'),
        'PGRST202' || '42883' => const DataException('server', 'الخدمة لم تُفعَّل على الخادم بعد'),
        _ => DataException('server', e.message),
      };
    } catch (e) {
      if (e is DataException) rethrow;
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  /// Pictures and voice: Saudi shops whose server has v178; replies: v182.
  bool _media = false, _v182 = false;
  final _mic = MicRecorder();
  final _files = <String, SupportMedia>{};

  @override
  VoiceRecorder? get recorder => _media ? _mic : null;

  @override
  bool get replies => _v182;

  @override
  Future<SupportPeek?> peek() => _call(() async {
        final r = await b.client.rpc('support_peek', params: {'p_shop': _shop()});
        if (r is! Map) return null;
        final last = SupportMessage.fromJson({'id': '', 'body': r['body'], 'from_developer': r['mine'] != true, 'created_at': r['at']});
        return SupportPeek(last: last, unread: (r['unread'] as num? ?? 0).toInt());
      });

  Future<SupportMedia> _file(Map<String, Object?> j) async {
    final id = '${j['id']}';
    final known = _files[id];
    if (known != null) return known;
    final bytes = base64Decode(await b.client.rpc('support_media', params: {'p_id': id}) as String);
    return _files[id] = j['media_kind'] == 'voice'
        ? SupportMedia.voice(bytes, Duration(seconds: (j['media_seconds'] as num? ?? 0).toInt()), wave: '${j['media_wave'] ?? ''}')
        : SupportMedia.image(bytes);
  }

  @override
  Future<List<SupportMessage>> thread() => _call(() async {
        final shop = _shop();
        if (HomeShop.saudi) {
          final v = await b.serverVersion();
          _media = v >= 178;
          _v182 = v >= 182;
        }
        final r = await b.client.rpc('support_thread', params: {'p_shop': shop});
        final rows = [for (final x in (r as List? ?? const [])) (x as Map).cast<String, Object?>()];
        // A closed conversation leaves nothing on the device either.
        _files.removeWhere((id, _) => rows.every((j) => j['id'] != id));
        return [for (final j in rows) SupportMessage.fromJson(j, media: j['media_kind'] == null ? null : await _file(j))];
      });

  @override
  Future<void> send(String body, {SupportMedia? media, String? replyTo}) => _call(() async {
        final t = body.trim();
        if ((t.isEmpty && media == null) || t.length > supportMaxLength) throw const DataException('invalid', 'الرسالة فارغة أو طويلة جداً');
        unawaited(b.registerPush(ask: true)); // so the developer's reply can notify
        if (_v182) {
          await b.client.rpc('support_write', params: {
            'p_shop': _shop(),
            'p_body': t,
            if (media != null) ...{
              'p_kind': media.kind.name,
              'p_data': base64Encode(media.bytes),
              'p_seconds': media.length.inSeconds,
              'p_wave': media.wave,
            },
            'p_reply': replyTo,
          });
          return;
        }
        if (media != null) {
          await b.client.rpc('support_send_media', params: {
            'p_shop': _shop(),
            'p_body': body,
            'p_kind': media.kind.name,
            'p_data': base64Encode(media.bytes),
            'p_seconds': media.length.inSeconds,
          });
          return;
        }
        await b.client.rpc('support_send', params: {'p_shop': _shop(), 'p_body': t});
      });
}

/// «الدعم الفني» as a session (v201): `support_chat_state` / `_request` /
/// `_cancel` / `_seen`. A server before v201 answers [SupportSession.off].
class SupabaseSupportSessions implements SupportSessionService {
  SupabaseSupportSessions(this.b);
  final SupabaseBackend b;

  String _shop() {
    final u = b.local.auth.current.user;
    final shop = b.shopId;
    if (u == null || shop == null || u.isDeveloper) throw DataException.permission;
    return shop;
  }

  Future<SupportSession> _rpc(String fn, [Map<String, Object?> more = const {}]) async {
    try {
      if (await b.serverVersion() < 201) return SupportSession.off;
      final r = await b.client.rpc(fn, params: {'p_shop': _shop(), ...more});
      return r is Map ? SupportSession.fromJson(r.cast<String, Object?>()) : SupportSession.off;
    } on sb.PostgrestException catch (e) {
      throw switch (e.code) {
        '42501' => DataException.permission,
        '54000' => const DataException('rate', 'طلبات كثيرة خلال ساعة، جرّب بعد قليل'),
        'PGRST202' || '42883' => const DataException('server', 'الخدمة لم تُفعَّل على الخادم بعد'),
        _ => DataException('server', e.message),
      };
    } catch (e) {
      if (e is DataException) rethrow;
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  @override
  Future<SupportSession> state() => _rpc('support_chat_state');

  @override
  Future<SupportSession> request(String subject) {
    unawaited(b.registerPush(ask: true)); // so «accepted» can ring
    return _rpc('support_chat_request', {'p_subject': subject.trim()});
  }

  @override
  Future<SupportSession> cancel() => _rpc('support_chat_cancel');

  @override
  Future<SupportSession> seen() => _rpc('support_chat_seen');
}

/// «اطلب الموافقة من الدعم» (v202): `device_help_state` / `device_help_request`
/// for this session's device, which is still waiting (so no shop id).
class SupabaseDeviceHelp implements DeviceHelpService {
  SupabaseDeviceHelp(this.b);
  final SupabaseBackend b;

  Future<DeviceHelp> _rpc(String fn, [Map<String, Object?>? params]) async {
    try {
      final r = await b.client.rpc(fn, params: params);
      return DeviceHelp.fromJson((r as Map).cast<String, Object?>());
    } on sb.PostgrestException catch (e) {
      throw switch (e.code) {
        'PGRST202' || '42883' => const DataException('server', 'الخدمة لم تُفعَّل على الخادم بعد'),
        '42501' => DataException.permission,
        _ => deviceHelpError(e.hint),
      };
    } catch (e) {
      if (e is DataException) rethrow;
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  @override
  Future<DeviceHelp> state() => _rpc('device_help_state');

  @override
  Future<DeviceHelp> request(String note) => _rpc('device_help_request', {'p_note': note.trim()});
}

/// The words of a chat in another language, through the shop's own `translate`
/// function (v182). Nothing is kept on the server.
class SupabaseTranslator implements Translator {
  SupabaseTranslator(this.b);
  final SupabaseBackend b;

  @override
  Future<List<String>> translate(List<String> texts, String to) async {
    try {
      final r = await b.client.functions.invoke('translate', body: {'shop': b.shopId, 'to': to, 'texts': texts}).timeout(const Duration(seconds: 20));
      return [for (final x in (r.data as Map)['texts'] as List) '$x'];
    } on sb.FunctionException catch (e) {
      throw DataException('translate', switch (e.status) {
        429 => tr('انتهى رصيد الترجمة لهذا الشهر'),
        403 || 404 || 503 => tr('الترجمة غير مفعّلة لهذا المحل بعد'),
        _ => tr('تعذّرت الترجمة، حاول بعد قليل'),
      });
    } catch (_) {
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }
}

/// Activity log read from the server (written by DB triggers).
class _RemoteActivity implements ActivityRepository {
  _RemoteActivity(this.b);
  final SupabaseBackend b;

  @override
  Stream<List<ActivityEntry>> watchActivity({int limit = 200}) async* {
    yield b.local.activityT.take(limit).toList();
    try {
      final rows = await b.client.from('activity_log').select().eq('shop_id', b.shopId ?? '').order('at', ascending: false).limit(limit);
      final names = {for (final m in b.local.membersT.values) m.email.toLowerCase(): m.label};
      b.local.activityT
        ..clear()
        ..addAll([
          for (final r in rows)
            () {
              final e = ActivityEntry.fromRow(r.cast());
              return ActivityEntry(id: e.id, at: e.at, action: e.action, userId: e.userId, email: e.email,
                  who: names[e.email?.toLowerCase()] ?? e.who, entity: e.entity, entityId: e.entityId, details: e.details, summary: e.summary);
            }(),
        ]);
      yield b.local.activityT.take(limit).toList();
    } catch (_) {}
  }

  @override
  Future<void> log(ActivityAction action) async {}
}

/// «حماية الأجهزة» (v157 `owner_*` functions): owner only, online only.
class SupabaseDevices implements DevicesService {
  SupabaseDevices(this.b);
  final SupabaseBackend b;

  Future<ShopDevices> _call(String fn, Map<String, Object?> params) async {
    try {
      return ShopDevices.fromJson((await b.client.rpc(fn, params: params) as Map).cast());
    } on sb.PostgrestException catch (e) {
      throw switch (e.code) {
        'PGRST202' || '42883' => const DataException('server', 'الخدمة لم تُفعَّل على الخادم بعد', 'الخدمة غير مفعّلة على الخادم بعد'),
        _ => deviceError(e.message),
      };
    } catch (_) {
      throw const DataException('network', 'لا يوجد اتصال — حاول بعد قليل', 'لا يوجد اتصال — حاول بعد قليل');
    }
  }

  String _shop() {
    final u = b.local.auth.current.user;
    final shop = b.shopId;
    if (u == null || shop == null || u.isDeveloper || u.role != Role.owner) throw DataException.permission;
    return shop;
  }

  @override
  Future<ShopDevices> load() async => _call('owner_devices', {'p_shop': _shop()});

  @override
  Future<ShopDevices> decide(String id, {required bool approve}) => _call('owner_decide_device', {'p_id': id, 'p_approve': approve});

  @override
  Future<ShopDevices> lockMember(String memberId, {required bool locked}) => _call('owner_lock_member', {'p_member': memberId, 'p_locked': locked});

  @override
  Future<ShopDevices> signOutOthers() async => _call('owner_sign_out_all', {'p_shop': _shop()});
}
