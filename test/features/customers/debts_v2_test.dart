import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_logic.dart';
import 'package:gold_shop_app/features/customers/debt_forms.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';
import 'package:gold_shop_app/features/settings/domain/cash_logic.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';

void main() {
  group('standalone debts (fake backend)', () {
    test('count in balance and debts list; payments reduce them', () async {
      final b = FakeBackend(signedInAs: Role.owner);
      final before = (await b.customers.watchBalances().first).firstWhere((x) => x.customer.id == 'c1');
      final d = await b.customers.addDebt(CustomerDebt.create(customerId: 'c1', date: '2026-11-05', amountUsd: 80, note: 'سلفة'));
      var bal = (await b.customers.watchBalances().first).firstWhere((x) => x.customer.id == 'c1');
      expect(bal.balanceUsd, before.balanceUsd + 80);
      var debts = await b.customers.watchDebts('c1').first;
      final mine = debts.firstWhere((x) => x.debtId == d.id);
      expect(mine.isStandalone, isTrue);
      expect(mine.saleId, isNull);
      expect(mine.remainingUsd, 80);

      await b.customers.addDebtPayment(DebtPayment.create(customerId: 'c1', amount: 30, debtId: d.id));
      // 1547.5 SYP at 154.75 = 10 USD
      await b.customers.addDebtPayment(DebtPayment.create(customerId: 'c1', amount: 1547.5, currency: Currency.syp, rate: 154.75, method: PayMethod.shamcash, debtId: d.id));
      debts = await b.customers.watchDebts('c1').first;
      expect(debts.firstWhere((x) => x.debtId == d.id).remainingUsd, 40);
      bal = (await b.customers.watchBalances().first).firstWhere((x) => x.customer.id == 'c1');
      expect(bal.balanceUsd, before.balanceUsd + 40);

      await b.customers.deleteDebt(d.id);
      expect((await b.customers.watchDebts('c1').first).where((x) => x.isStandalone), isEmpty);
    });

    test('only owner/manager may add; sales role may not', () async {
      final b = FakeBackend(signedInAs: Role.sales);
      expect(() => b.customers.addDebt(CustomerDebt.create(customerId: 'c1', date: '2026-11-05', amountUsd: 5)), throwsA(isA<DataException>()));
    });

    test('debt payments of a day', () async {
      final b = FakeBackend(signedInAs: Role.owner);
      final now = DateTime.now();
      await b.customers.addDebtPayment(DebtPayment.create(customerId: 'c2', amount: 20, saleId: 's2', paidAt: now));
      final today = await b.customers.watchAllDebtPayments(range: DateRange.day(isoDate(now))).first;
      expect(today.single.amountUsd, 20);
      expect(await b.customers.watchAllDebtPayments(range: const DateRange.day('2001-01-01')).first, isEmpty);
    });
  });

  group('models', () {
    test('debt payment row round trip with method/currency/rate', () {
      final p = DebtPayment.create(customerId: 'c', amount: 3095, currency: Currency.syp, rate: 154.75, method: PayMethod.card, debtId: 'd');
      expect(p.amountUsd, 20);
      final r = DebtPayment.fromRow(p.toRow('shop'));
      expect((r.method, r.currency, r.amount, r.rate, r.amountUsd, r.debtId), (PayMethod.card, Currency.syp, 3095, 154.75, 20, 'd'));
    });
    test('legacy row without method/amount reads as USD cash', () {
      final r = DebtPayment.fromRow({'id': 'x', 'customer_id': 'c', 'amount_usd': 12, 'paid_at': '2026-11-01T10:00:00Z'});
      expect((r.method, r.currency, r.amount, r.rate), (PayMethod.cash, Currency.usd, 12, null));
    });
    test('USD payment drops the rate', () {
      expect(DebtPayment.create(customerId: 'c', amount: 5, rate: 99).rate, isNull);
    });
    test('CustomerDebt row round trip', () {
      final d = CustomerDebt.create(customerId: 'c', date: '2026-11-30', amountUsd: 12.5, note: 'n');
      final r = CustomerDebt.fromRow(d.toRow('s'));
      expect((r.customerId, r.date, r.amountUsd, r.note), ('c', '2026-11-30', 12.5, 'n'));
    });
  });

  group('forms logic', () {
    test('validate standalone debt', () {
      expect(validateStandaloneDebt(''), isNotNull);
      expect(validateStandaloneDebt('0'), isNotNull);
      expect(validateStandaloneDebt('٢٥'), isNull);
    });
    test('payment lines: usd + syp at rate, over-payment rejected', () {
      final ok = readDebtPayment(
        [const PayLineDraft(amountText: '50'), const PayLineDraft(currency: Currency.syp, method: PayMethod.shamcash, amountText: '1547.5')],
        '154.75',
        150,
        100,
      );
      expect(ok.ok, isTrue);
      expect(ok.lines, hasLength(2));
      expect(ok.sumUsd, closeTo(60, 1e-9));
      expect(ok.rate, 154.75);
      expect(readDebtPayment([const PayLineDraft(amountText: '150')], '', 150, 100).error, contains('أكبر'));
      expect(readDebtPayment([const PayLineDraft(amountText: '')], '', 150, 100).ok, isFalse);
      expect(readDebtPayment([const PayLineDraft(currency: Currency.syp, amountText: '100')], '', 150, 100).ok, isFalse);
    });
  });

  test('statement text includes the standalone debt in the owed total', () {
    final d = Debt(standalone: CustomerDebt.create(customerId: 'c', date: '2026-11-30', amountUsd: 75), paidUsd: 25);
    final t = statementText(shopName: 'م', customer: Customer.create(name: 'س'), sales: const [], debts: [d]);
    expect(t, contains('50.00'));
  });

  group('cash close with debt payments', () {
    test('counted per method and currency', () {
      final pays = [
        DebtPayment.create(customerId: 'c', amount: 20),
        DebtPayment.create(customerId: 'c', amount: 15475, currency: Currency.syp, rate: 154.75),
        DebtPayment.create(customerId: 'c', amount: 7, method: PayMethod.card),
        DebtPayment.create(customerId: 'c', amount: 1000, currency: Currency.syp, rate: 154.75, method: PayMethod.shamcash),
      ];
      final e = expectedByBucket(const [], pays);
      expect(e['usd_cash'], 20);
      expect(e['syp_cash'], 15475);
      expect(e['card'], 7);
      expect(e['shamcash_syp'], 1000);
      expect(visibleBuckets(e).map((b) => b.key), containsAll(['card', 'shamcash_syp']));
    });
  });

  group('update service', () {
    String json(String v, [String extra = '']) =>
        '{"version":"$v","platforms":{"android":{"version":"$v","url":"http://x/a.apk"}}$extra}';
    test('up to date carries coming_soon from the file', () async {
      final c = UpdateChecker(platformKey: 'android', fetch: (_) async => json('1.0.1', ',"coming_soon":["أ","ب"]'));
      final r = await c.check(shopId: 'dar_dahab', currentVersion: '1.0.1');
      expect((r as UpToDate).comingSoon, ['أ', 'ب']);
    });
    test('missing or empty coming_soon falls back', () async {
      final c = UpdateChecker(platformKey: 'android', fetch: (_) async => json('1.0.1', ',"coming_soon":[]'));
      expect(((await c.check(shopId: 's', currentVersion: '1.0.1')) as UpToDate).comingSoon, kComingSoonFallback);
      expect(kComingSoonFallback, contains('الديون المستقلة ودفعاتها بالصندوق'));
    });
    test('newer version is offered, failure is reported', () async {
      final c = UpdateChecker(platformKey: 'android', fetch: (_) async => json('1.1.0'));
      expect(await c.check(shopId: 's', currentVersion: '1.0.1'), isA<UpdateAvailable>());
      final bad = UpdateChecker(platformKey: 'android', fetch: (_) async => throw Exception('offline'));
      expect(await bad.check(shopId: 's', currentVersion: '1.0.1'), isA<UpdateUnknown>());
    });
  });
}
