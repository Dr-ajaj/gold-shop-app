import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/data/sha256.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/domain/activity_logic.dart';
import 'package:gold_shop_app/features/settings/domain/cash_logic.dart';
import 'package:gold_shop_app/features/settings/domain/free_logic.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';

Sale sale(String id, {int karat = 21, double w = 1, double recv = 100, List<PaymentLine> pay = const [], String date = '2026-11-05'}) =>
    Sale(id: id, date: date, karat: karat, price: 100, weight: w, receivedUsd: recv, payments: pay);

void main() {
  group('stock', () {
    test('opening + purchases - sales per karat, in centigrams', () {
      final l = stockLine(
        21,
        opening: 150,
        purchases: [Purchase.create(date: 'd', karat: 21, price: 100, weight: 10.1), Purchase.create(date: 'd', karat: 24, price: 100, weight: 3)],
        sales: [sale('a', w: 4.31), sale('b', w: 4.31), sale('c', karat: 18, w: 9)],
      );
      expect(l.purchased, 10.1);
      expect(l.sold, 8.62);
      expect(l.current, 151.48);
    });
    test('deleted rows are ignored and negative stock is possible', () {
      final l = stockLine(14, opening: 0, purchases: const [], sales: [sale('a', karat: 14, w: 2), sale('b', karat: 14, w: 5).copyWith(deletedAt: () => DateTime(2026))]);
      expect(l.current, -2);
    });
    test('five karats listed', () => expect(stockLines(opening: const {}, purchases: const [], sales: const []).map((x) => x.karat), [24, 22, 21, 18, 14]));
  });

  group('cash close', () {
    final sales = [
      sale('1', recv: 200, pay: const [
        PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 150),
        PaymentLine(method: PayMethod.cash, currency: Currency.syp, amount: 7737.5),
        PaymentLine(method: PayMethod.change, currency: Currency.syp, amount: 1000),
      ]),
      sale('2', recv: 50), // no lines -> cash USD
      sale('3', recv: 80, pay: const [PaymentLine(method: PayMethod.shamcash, currency: Currency.usd, amount: 80)]),
    ];
    test('expected per bucket; change comes out of SYP cash', () {
      final e = expectedByBucket(sales);
      expect(e['usd_cash'], 200);
      expect(e['syp_cash'], 6737.5);
      expect(e['shamcash'], 80);
      expect(e['card'], 0);
    });
    test('cash always shown, others only when used', () {
      expect(visibleBuckets(expectedByBucket(const [])).map((b) => b.key), ['usd_cash', 'syp_cash']);
      expect(visibleBuckets(expectedByBucket(sales)).map((b) => b.key), ['usd_cash', 'syp_cash', 'shamcash']);
    });
    test('differences', () {
      final e = expectedByBucket(sales);
      expect(diffText(cashDiff(203, 200), syp: false), '+3.00');
      expect(diffText(cashDiff(200, 200), syp: false), '0.00 ✓');
      expect(closeDifferences(counted: {'usd_cash': 195, 'shamcash': 80}, expected: e), ['كاش دولار -5.00']);
    });
  });

  test('free version countdown', () {
    final now = DateTime(2026, 11, 5, 10);
    final l = freeLeft(now.add(const Duration(days: 4, hours: 21, minutes: 12)), now);
    expect(l.days, 5);
    expect(l.label, 'باقي 5 أيام');
    expect(l.unitHours, 21);
    expect(freeLeft(now.subtract(const Duration(hours: 1)), now).expired, isTrue);
    expect(freeLeft(now.add(const Duration(hours: 5)), now).low, isTrue);
  });

  test('versions and urls', () {
    expect(isNewerVersion('1.2.0', '1.1.9'), isTrue);
    expect(isNewerVersion('1.0.0', '1.0.0+3'), isFalse);
    expect(inviteUrl('dar_dahab', 'ABC234'), 'https://mohammed0509152608-dot.github.io/gold-shop-app/dar_dahab/?join=ABC234');
  });

  test('update checker', () async {
    UpdateChecker mk(String json) => UpdateChecker(platformKey: 'android', fetch: (_) async => json);
    final r = await mk('{"version":"1.1.0","platforms":{"android":{"version":"1.1.0","url":"https://x/a.apk"}}}').check(shopId: 's', currentVersion: '1.0.0');
    expect((r as UpdateAvailable).info.downloadUrl, 'https://x/a.apk');
    expect(await mk('{"version":"1.0.0","platforms":{}}').check(shopId: 's', currentVersion: '1.0.0'), isA<UpToDate>());
    expect(await mk('{"version":"0.0.0"}').check(shopId: 's', currentVersion: '1.0.0'), isA<UpdateUnknown>());
    expect(await UpdateChecker(fetch: (_) => throw Exception('x')).check(shopId: 's', currentVersion: '1'), isA<UpdateUnknown>());
  });

  test('sha256 known vector', () => expect(sha256Hex('abc'), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'));

  test('activity filters', () {
    final e = [
      ActivityEntry(id: '1', at: DateTime(2026, 11, 1), action: ActivityAction.add, who: 'a'),
      ActivityEntry(id: '2', at: DateTime(2026, 11, 2), action: ActivityAction.login, who: 'b'),
      ActivityEntry(id: '3', at: DateTime(2026, 11, 3), action: ActivityAction.logout, who: 'b'),
    ];
    expect(filterActivity(e, actions: {ActivityAction.login, ActivityAction.logout}).map((x) => x.id), ['3', '2']);
    expect(filterActivity(e, who: 'a').single.id, '1');
    expect(activityPeople(e), ['a', 'b']);
  });
}
