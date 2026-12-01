import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

/// Real prices: gold from sp-today; USD/SYP from sp-today (default) or the
/// «الليرة الآن» Telegram preview, each the other's fallback. Starts from the last stored snapshots; a failed fetch keeps them
/// (offline) and a page that can't be parsed raises [SourceStatus.formatChanged].
/// Every successful fetch is stored in `price_snapshots`.
class LivePricesService implements PricesService {
  LivePricesService({
    required this.settings,
    required this.snapshots,
    required this.clock,
    Fetch? fetch,
    this.telegramUrl = 'https://t.me/s/sy2naw',
  }) : _fetch = fetch ?? httpFetch {
    _snapSub = snapshots.watchLatest().listen((l) {
      if (_state.gold.isEmpty && l.gold != null) {
        _state = _state.copyWith(gold: l.gold!.gold, goldUpdatedAt: () => l.gold!.takenAt);
      }
      if (_state.fx == null && l.fx != null) {
        _state = _state.copyWith(fx: () => l.fx!.fx, fxUpdatedAt: () => l.fx!.takenAt);
      }
      _hub.notify();
    });
  }

  final SettingsRepository settings;
  final PriceSnapshotsRepository snapshots;
  final AppClock clock;
  final String telegramUrl;
  final Fetch _fetch;
  final _hub = ChangeHub();
  PricesState _state = const PricesState();
  late final StreamSubscription<Object?> _snapSub;

  @override
  PricesState get current {
    final s = settings.current;
    var st = _state.copyWith(convSide: s.convSide);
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
    _set(_state.copyWith(goldStatus: SourceStatus.loading, fxStatus: SourceStatus.loading));
    await Future.wait([_refreshGold(), _refreshFx()]);
  }

  Future<void> _refreshGold() async {
    String html;
    try {
      html = await _fetch(SpTodayGoldParser.page);
    } catch (_) {
      _set(_state.copyWith(goldStatus: SourceStatus.offline));
      return;
    }
    final r = const SpTodayGoldParser().parse({21: html});
    if (r is GoldOk) {
      final now = clock.now();
      _set(_state.copyWith(gold: r.byKarat, goldUpdatedAt: () => now, goldStatus: SourceStatus.ok));
      await _store(PriceSnapshot(id: newId(), takenAt: now, source: PriceSourceKind.spToday, gold: r.byKarat));
    } else {
      _set(_state.copyWith(goldStatus: SourceStatus.formatChanged));
    }
  }

  /// USD/SYP from the chosen source ([ShopSettings.pricesSource]); when it
  /// fails the other source is tried and [PricesState.fallbackNotice] is set.
  Future<void> _refreshFx() async {
    final pref = settings.current.pricesSource;
    final order = pref == PricesSourcePref.telegram
        ? [PricesSourcePref.telegram, PricesSourcePref.site]
        : [PricesSourcePref.site, PricesSourcePref.telegram];
    SourceStatus? firstFail;
    for (final src in order) {
      final r = await _fetchFx(src);
      if (r is FxOk) {
        final now = clock.now();
        final notice = src == pref ? null : 'تعذّر ${pref.labelAr} — الصرف من ${src.labelAr}';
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
    await _snapSub.cancel();
    await _hub.dispose();
  }
}
