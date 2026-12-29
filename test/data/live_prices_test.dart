import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';

void main() {
  final sp = File('packages/gold_core/test/fixtures/sp_today_21k_usd.html').readAsStringSync();
  final tg = File('packages/gold_core/test/fixtures/telegram_sy2naw.html').readAsStringSync();

  LivePricesService make(FakeBackend b, Fetch f) =>
      LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: f);

  test('fetches both sources, stores snapshots, SYP = USD x sell', () async {
    final b = FakeBackend(signedInAs: Role.owner, seed: false);
    final p = make(b, (u) async => u.host == 't.me' ? tg : sp);
    await p.refresh();
    final s = p.current;
    expect(s.goldStatus, SourceStatus.ok);
    expect(s.fxStatus, SourceStatus.ok);
    expect(s.gold[21]!.usdSell, 105.0);
    expect(s.sypPerGram(21, Side.sell), 105.0 * s.fx!.sell);
    expect(b.snapshotsT.length, 2);
  });

  test('format change keeps last prices and flags it', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final p = make(b, (u) async => '<html>new design</html>');
    await Future<void>.delayed(Duration.zero);
    await p.refresh();
    expect(p.current.goldStatus, SourceStatus.formatChanged);
    expect(p.current.formatChanged, isTrue);
    expect(p.current.gold[21]!.usdBuy, 103.0); // last snapshot kept
  });

  test('offline keeps last prices', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final p = make(b, (u) async => throw const SocketException('no net'));
    await Future<void>.delayed(Duration.zero);
    await p.refresh();
    expect(p.current.goldStatus, SourceStatus.offline);
    expect(p.current.fx, isNotNull);
  });

  test('manual override wins', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final p = make(b, (u) async => sp);
    await p.setManual(fx: const FxRate(buy: 1, sell: 2));
    expect(p.current.fx!.sell, 2);
    expect(p.current.manualFx, isTrue);
    await p.clearManual();
    expect(p.current.manualFx, isFalse);
  });

  test('FX from the site first; telegram is the fallback with a notice', () async {
    const usd = '<p>Buy</p><p><span>159.00</span><span>SYP (new)</span></p><p>Sell</p><p><span>159.75</span><span>SYP (new)</span></p>';
    final b = FakeBackend(signedInAs: Role.owner, seed: false);
    var siteUp = true;
    final p = make(b, (u) async {
      if (u.host == 't.me') return tg;
      if (u.path.contains('currency')) return siteUp ? usd : throw const SocketException('down');
      return sp;
    });
    await p.refresh();
    expect(p.current.fx, const FxRate(buy: 159.00, sell: 159.75));
    expect(p.current.fallbackNotice, isNull);
    siteUp = false;
    await p.refresh();
    expect(p.current.fxStatus, SourceStatus.ok);
    expect(p.current.fallbackNotice, isNotNull);
  });

  test('the Saudi base never asks Telegram for the dollar, even with the site down (owner, 2026-12-29)', () async {
    HomeShop.saudi = true;
    addTearDown(() => HomeShop.saudi = false);
    final b = FakeBackend(signedInAs: Role.owner, seed: false);
    final asked = <String>[];
    final p = make(b, (u) async {
      asked.add(u.host);
      if (u.host == 't.me') return tg;
      if (u.path.contains('currency')) throw const SocketException('down');
      return sp;
    });
    await p.refresh();
    expect(asked, isNot(contains('t.me')));
    expect(b.snapshotsT.where((s) => s.source == PriceSourceKind.telegram), isEmpty);
    expect(p.current.fxStatus, isNot(SourceStatus.ok));
  });

  group('shop server (fetch-prices)', () {
    PriceSnapshot goldSnap(DateTime at, double sell) =>
        PriceSnapshot(id: 'g$sell', takenAt: at, source: PriceSourceKind.spToday, gold: {21: KaratPrice(usdBuy: sell - 2, usdSell: sell)});
    PriceSnapshot fxSnap(DateTime at, double sell, PriceSourceKind k) =>
        PriceSnapshot(id: 'f$sell', takenAt: at, source: k, fx: FxRate(buy: sell - 0.5, sell: sell));

    test('server ok: no device fetch, shows the pulled snapshots', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      var deviceCalls = 0;
      final now = b.clock.now();
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock,
          fetch: (u) async { deviceCalls++; return sp; },
          server: () async {
            // what pullPrices() does: the server rows land in the local table
            b.snapshotsT..add(goldSnap(now, 108))..add(fxSnap(now, 155, PriceSourceKind.spToday));
            b.changed();
            return const ServerPricesResult(goldStatus: 'ok', fxStatus: 'ok', fxSource: 'sp_today');
          });
      await p.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(deviceCalls, 0);
      expect(p.current.goldStatus, SourceStatus.ok);
      expect(p.current.fxStatus, SourceStatus.ok);
      expect(p.current.gold[21]!.usdSell, 108);
      expect(p.current.fx!.sell, 155);
      expect(p.current.fallbackNotice, isNull);
    });

    test('server unreachable: the device fetches as before', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock,
          fetch: (u) async => u.host == 't.me' ? tg : sp, server: () async => null);
      await p.refresh();
      expect(p.current.goldStatus, SourceStatus.ok);
      expect(p.current.gold[21]!.usdSell, 105.0);
      expect(p.current.fxStatus, SourceStatus.ok);
    });

    test('server gold ok but fx failed: only fx is fetched on the device', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final hosts = <String>[];
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock,
          fetch: (u) async { hosts.add('${u.host}${u.path}'); return u.host == 't.me' ? tg : '<p>redesigned</p>'; },
          server: () async => const ServerPricesResult(goldStatus: 'cached', fxStatus: 'suspicious'));
      await p.refresh();
      expect(hosts.any((h) => h.contains('/gold/')), isFalse);
      expect(hosts.any((h) => h.contains('currency') || h.startsWith('t.me')), isTrue);
      expect(p.current.goldStatus, SourceStatus.ok);
    });

    test('server used the other FX source: notice shown', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock,
          fetch: (u) async => sp,
          server: () async => const ServerPricesResult(goldStatus: 'ok', fxStatus: 'ok', fxSource: 'telegram'));
      await p.refresh();
      expect(p.current.fallbackNotice, isNotNull);
    });

    test('a newer snapshot from sync replaces the shown price; an older one does not', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final t0 = b.clock.now();
      b.snapshotsT.add(goldSnap(t0, 100));
      final p = make(b, (u) async => sp);
      await Future<void>.delayed(Duration.zero);
      expect(p.current.gold[21]!.usdSell, 100);
      b.snapshotsT.add(goldSnap(t0.add(const Duration(minutes: 15)), 110));
      b.changed();
      await Future<void>.delayed(Duration.zero);
      expect(p.current.gold[21]!.usdSell, 110);
      b.snapshotsT.add(goldSnap(t0.subtract(const Duration(hours: 1)), 90));
      b.changed();
      await Future<void>.delayed(Duration.zero);
      expect(p.current.gold[21]!.usdSell, 110);
    });

    test('fromResponse reads this shop only', () {
      const data = {'mode': 'user', 'results': {'s1': {'goldStatus': 'ok', 'fxStatus': 'cached', 'fxSource': null}}};
      expect(ServerPricesResult.fromResponse(data, 's1')!.fxOk, isTrue);
      expect(ServerPricesResult.fromResponse(data, 's2'), isNull);
      expect(ServerPricesResult.fromResponse('x', 's1'), isNull);
    });
  });

  test('server snapshot row keeps the authority lira gram (syp_buy/syp_sell)', () {
    final row = {
      'id': 'x',
      'taken_at': '2026-12-17T11:30:04Z',
      'source': 'sp_today',
      'gold': {
        '21': {'usd_buy': 103, 'usd_sell': 105, 'syp_buy': 16350, 'syp_sell': 16650},
        '22': {'usd_buy': 106, 'usd_sell': 108},
      },
    };
    final s = PriceSnapshot.fromRow(row);
    expect(s.gold[21]!.sypSell, 16650.0);
    expect(s.gold[22]!.sypSell, isNull);
    final back = s.toRow('shop')['gold'] as Map;
    expect((back['21'] as Map)['syp_buy'], 16350.0);
    expect((back['22'] as Map).containsKey('syp_buy'), isFalse);
  });
}
