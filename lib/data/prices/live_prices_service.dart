import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../contracts.dart';
import '../watch.dart';

/// Fetches raw text for a URL (injectable for tests).
typedef Fetch = Future<String> Function(Uri url);

Future<String> httpFetch(Uri url) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await c.getUrl(url);
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (GoldShopApp)');
    final res = await req.close().timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}', uri: url);
    return await res.transform(utf8.decoder).join();
  } finally {
    c.close(force: true);
  }
}

/// Works on the web too (the Saudi source allows other sites to read it).
Future<String> webFetch(Uri url) async {
  final res = await http.get(url).timeout(const Duration(seconds: 20));
  if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', url);
  return utf8.decode(res.bodyBytes);
}

/// Outcome of the shop server's `fetch-prices` for this shop.
class ServerPricesResult {
  const ServerPricesResult({required this.goldStatus, required this.fxStatus, this.fxSource});

  /// ok | cached | offline | format_changed | suspicious | error
  final String goldStatus, fxStatus;

  /// sp_today | telegram (where the stored USD/SYP came from).
  final String? fxSource;

  bool get goldOk => goldStatus == 'ok' || goldStatus == 'cached';
  bool get fxOk => fxStatus == 'ok' || fxStatus == 'cached';

  /// `{"mode":…, "results": {"<shop id>": {"goldStatus":…, "fxStatus":…, "fxSource":…}}}`
  static ServerPricesResult? fromResponse(Object? data, String shopId) {
    if (data is! Map) return null;
    final r = (data['results'] as Map?)?[shopId];
    if (r is! Map || r['goldStatus'] is! String || r['fxStatus'] is! String) return null;
    return ServerPricesResult(goldStatus: r['goldStatus'] as String, fxStatus: r['fxStatus'] as String, fxSource: r['fxSource'] as String?);
  }
}

/// Server-side refresh (see [ServerPricesResult]); null = server not usable.
typedef ServerRefresh = Future<ServerPricesResult?> Function();

/// Real prices: gold from sp-today; USD/SYP from sp-today (default) or the
/// «الليرة الآن» Telegram preview, each the other's fallback. Starts from the last stored snapshots; a failed fetch keeps them
/// (offline) and a page that can't be parsed raises [SourceStatus.formatChanged].
/// Every successful fetch is stored in `price_snapshots`.
///
/// [saudi] shops use the world gold price instead ([WorldGoldParser]); there
/// is no exchange rate to fetch, the riyal is pegged to the dollar.
class LivePricesService implements PricesService {
  LivePricesService({
    required this.settings,
    required this.snapshots,
    required this.clock,
    Fetch? fetch,
    bool saudi = false,
    bool Function()? saudiNow,
    this.server,
    this.autoAllowed,
    this.repull,
    this.every,
    this.telegramUrl = 'https://t.me/s/sy2naw',
  }) : _saudiOf = saudiNow ?? (() => saudi),
       _fetchGiven = fetch {
    _listen();
    if (every != null) _timer = Timer.periodic(every!, (_) => unawaited(_tick()));
  }

  /// How often the Saudi base app fetches by itself while it is open
  /// (REFERENCE §74): the server keeps only what the charts need.
  static const autoEvery = Duration(minutes: 5);

  /// A fetch this recent (by any device or the server) makes the next
  /// automatic one wait for the turn after.
  static const _fresh = Duration(minutes: 4, seconds: 30);

  /// The newest stored snapshot of the market of now wins: the last one on
  /// start, then any newer one that arrives with sync (the shop server's
  /// fetch, or another device's).
  void _listen() {
    _snapSub = snapshots.watchLatest().listen((l) {
      final g = l.gold, f = l.fx;
      if (g != null && (_state.gold.isEmpty || _newer(g.takenAt, _state.goldUpdatedAt))) {
        _state = _state.copyWith(gold: g.gold, goldUpdatedAt: () => g.takenAt);
      }
      if (f != null && (_state.fx == null || _newer(f.takenAt, _state.fxUpdatedAt))) {
        _state = _state.copyWith(fx: () => f.fx, fxUpdatedAt: () => f.takenAt);
      }
      _hub.notify();
    });
  }

  static bool _newer(DateTime a, DateTime? b) => b == null || a.isAfter(b);

  final SettingsRepository settings;
  final PriceSnapshotsRepository snapshots;
  final AppClock clock;
  final String telegramUrl;
  final bool Function() _saudiOf;
  final Fetch? _fetchGiven;

  /// The Saudi market now: the world gold price, no exchange rate. Fixed by
  /// `saudi`, or followed through `saudiNow` (the Saudi base app, whose
  /// market moves with the chosen currency).
  bool get saudi => _saudiOf();
  Fetch get _fetch => _fetchGiven ?? (saudi ? webFetch : httpFetch);

  /// Reads the stored prices of the market of now from the shop server
  /// (after [marketChanged]). Null = the stored ones are all on the device.
  final Future<void> Function()? repull;

  /// Fetches by itself every [every] while open; null = only when asked.
  final Duration? every;
  Timer? _timer;

  /// The shop server's fetch; tried first by [refresh]. Null = device only.
  final ServerRefresh? server;

  /// Automatic prices allowed by the shop's plan (`auto_prices`); false →
  /// [refresh] does nothing and prices are typed by hand. Null = allowed.
  final bool Function()? autoAllowed;
  final _hub = ChangeHub();
  PricesState _state = const PricesState();
  late StreamSubscription<Object?> _snapSub;

  @override
  PricesState get current {
    final s = settings.current;
    var st = _state.copyWith(convSide: s.convSide);
    // A Syrian shop on the Saudi base that picked الليرة اليوم for gold: the
    // lira gram is the USD gram × the dollar rate, the authority's official
    // lira grams are kept only where a karat has no USD price (its backup).
    if (HomeShop.saudi && !saudi && s.goldSource == GoldSourcePref.spToday) {
      st = st.copyWith(gold: {
        for (final e in st.gold.entries)
          e.key: e.value.usdSell > 0 ? KaratPrice(usdBuy: e.value.usdBuy, usdSell: e.value.usdSell) : e.value,
      });
    }
    if (s.manualGold != null) st = st.copyWith(gold: {...st.gold, ...s.manualGold!}, manualGold: true);
    if (s.manualFx != null) st = st.copyWith(fx: () => s.manualFx, manualFx: true);
    return st;
  }

  @override
  Stream<PricesState> watch() => _hub.watch(() => current);

  void _set(PricesState s) {
    _state = s;
    _hub.notify();
  }

  @override
  Future<void> refresh() async {
    if (!(autoAllowed?.call() ?? true)) return;
    if (saudi) {
      _set(_state.copyWith(goldStatus: SourceStatus.loading));
      await _refreshWorldGold();
      return;
    }
    _set(_state.copyWith(goldStatus: SourceStatus.loading, fxStatus: SourceStatus.loading));
    ServerPricesResult? r;
    if (server != null) {
      try {
        r = await server!();
      } catch (_) {
        r = null;
      }
    }
    if (r != null) {
      // Snapshots were pulled by [server]; the listener already shows them.
      if (r.goldOk) _set(_state.copyWith(goldStatus: SourceStatus.ok));
      if (r.fxOk) {
        final pref = _fxPref;
        final want = pref == PricesSourcePref.telegram ? 'telegram' : 'sp_today';
        final notice = (r.fxSource == null || r.fxSource == want) ? null : tr('تعذّر {0} — الصرف من {1}', [pref.labelAr, pref == PricesSourcePref.telegram ? PricesSourcePref.site.labelAr : PricesSourcePref.telegram.labelAr]);
        _set(_state.copyWith(fxStatus: SourceStatus.ok, fallbackNotice: () => notice));
      }
    }
    // Whatever the server couldn't do, the device does, as before.
    await Future.wait([
      if (r == null || !r.goldOk) _refreshGold(),
      if (r == null || !r.fxOk) _refreshFx(),
    ]);
  }

  @override
  void marketChanged() {
    // Nothing of the other market stays on screen: the stored prices of this
    // one come at once, then its own fetch.
    final old = _snapSub;
    _set(PricesState(convSide: _state.convSide));
    _listen();
    unawaited(old.cancel());
    unawaited(_afterMove());
  }

  Future<void> _afterMove() async {
    if (repull != null) {
      try {
        await repull!();
      } catch (_) {/* the device's own stay */}
    }
    if (settings.current.autoRefresh) await refresh();
  }

  /// The automatic fetch: skipped while the shown prices are fresh, so
  /// devices that are open together don't each store the same prices.
  Future<void> _tick() async {
    if (!settings.current.autoRefresh || _state.loading) return;
    final now = clock.now();
    bool fresh(DateTime? t) => t != null && now.difference(t) < _fresh;
    if (fresh(_state.goldUpdatedAt) && (saudi || fresh(_state.fxUpdatedAt))) return;
    await refresh();
  }

  Future<void> _refreshWorldGold() async {
    String body;
    try {
      body = await _fetch(WorldGoldParser.url);
    } catch (_) {
      _set(_state.copyWith(goldStatus: SourceStatus.offline));
      return;
    }
    await _takeGold(const WorldGoldParser().parse(body), PriceSourceKind.world);
  }

  Future<void> _refreshGold() async {
    String html;
    try {
      html = await _fetch(SpTodayGoldParser.page);
    } catch (_) {
      _set(_state.copyWith(goldStatus: SourceStatus.offline));
      return;
    }
    await _takeGold(const SpTodayGoldParser().parse({21: html}), PriceSourceKind.spToday);
  }

  Future<void> _takeGold(GoldParse r, PriceSourceKind source) async {
    if (r is GoldOk) {
      final now = clock.now();
      _set(_state.copyWith(gold: r.byKarat, goldUpdatedAt: () => now, goldStatus: SourceStatus.ok));
      await _store(PriceSnapshot(id: newId(), takenAt: now, source: source, gold: r.byKarat));
    } else {
      _set(_state.copyWith(goldStatus: SourceStatus.formatChanged));
    }
  }

  /// The dollar source: the shop's choice; always الليرة اليوم on the Saudi
  /// base, whose Syrian market offers no choice (and no Telegram).
  PricesSourcePref get _fxPref => HomeShop.saudi ? PricesSourcePref.site : settings.current.pricesSource;

  /// USD/SYP from the chosen source ([ShopSettings.pricesSource]); when it
  /// fails the other source is tried and [PricesState.fallbackNotice] is set.
  Future<void> _refreshFx() async {
    final pref = _fxPref;
    // The Saudi base never falls back to Telegram (owner, 2026-12-29).
    final order = HomeShop.saudi
        ? [PricesSourcePref.site]
        : pref == PricesSourcePref.telegram
        ? [PricesSourcePref.telegram, PricesSourcePref.site]
        : [PricesSourcePref.site, PricesSourcePref.telegram];
    SourceStatus? firstFail;
    for (final src in order) {
      final r = await _fetchFx(src);
      if (r is FxOk) {
        final now = clock.now();
        final notice = src == pref ? null : tr('تعذّر {0} — الصرف من {1}', [pref.labelAr, src.labelAr]);
        _set(_state.copyWith(fx: () => r.usd, fxUpdatedAt: () => now, fxStatus: SourceStatus.ok, fallbackNotice: () => notice));
        final kind = src == PricesSourcePref.site ? PriceSourceKind.spToday : PriceSourceKind.telegram;
        await _store(PriceSnapshot(id: newId(), takenAt: now, source: kind, fx: r.usd));
        return;
      }
      // Network failure / nothing found keeps the last rate (offline); a page
      // that can't be read is a format change.
      firstFail ??= r is FxFormatError ? SourceStatus.formatChanged : SourceStatus.offline;
    }
    _set(_state.copyWith(fxStatus: firstFail ?? SourceStatus.offline, fallbackNotice: () => null));
  }

  /// One FX source; network errors come back as [FxMissing].
  Future<FxParse> _fetchFx(PricesSourcePref src) async {
    try {
      if (src == PricesSourcePref.site) return const SpTodayFxParser().parse(await _fetch(SpTodayFxParser.page));
      return pickFx(telegramPreviewPosts(await _fetch(Uri.parse(telegramUrl))));
    } catch (_) {
      return const FxMissing();
    }
  }

  Future<void> _store(PriceSnapshot s) async {
    try {
      await snapshots.add(s);
    } catch (_) {/* snapshot storage is best effort */}
  }

  @override
  Future<void> setManual({Map<int, KaratPrice>? gold, FxRate? fx}) async {
    final s = settings.current;
    await settings.save(s.copyWith(
      manualGold: gold != null ? () => {...?s.manualGold, ...gold} : null,
      manualFx: fx != null ? () => fx : null,
    ));
    _hub.notify();
  }

  @override
  Future<void> clearManual() async {
    await settings.save(settings.current.copyWith(manualGold: () => null, manualFx: () => null));
    _hub.notify();
  }

  Future<void> dispose() async {
    _timer?.cancel();
    await _snapSub.cancel();
    await _hub.dispose();
  }
}
