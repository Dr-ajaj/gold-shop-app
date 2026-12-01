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
}

