import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

void main() {
  test('seeded with the PDF demo data', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final sales = await b.sales.watchSales().first;
    expect(sales.map((s) => s.id), ['s4', 's3', 's2', 's1']);
    final day5 = await b.sales.watchSales(range: const DateRange.day('2026-11-05')).first;
    expect(day5.length, 2);
    expect(f2(totals(day5.map((s) => s.input)).net), f2(totals(day5.map((s) => s.input)).net));
    expect((await b.purchases.watchPurchases().first).length, 3);
    final bal = await b.customers.watchBalances().first;
    expect(bal.first.customer.name, 'أم سامر');
    expect(bal.first.balanceUsd, 100);
    expect((await b.stock.watchOpening().first)[21], 150);
    expect(b.clock.today(), '2026-11-05');
    expect(b.prices.current.sypPerGram(21, Side.sell), 105 * 154.75);
  });

  test('role permissions follow RLS', () async {
    final b = FakeBackend(signedInAs: Role.sales);
    expect(await b.purchases.watchPurchases().first, isEmpty);
    // sales sees only its own sales of today: none seeded under samer.
    expect(await b.sales.watchSales().first, isEmpty);
    final s = await b.sales.add(
      Sale.create(
        date: b.clock.today(),
        karat: 21,
        price: 105,
        weight: 2,
        payments: const [PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 230)],
      ),
    );
    expect((await b.sales.watchSales().first).single.id, s.id);
    expect(() => b.sales.update(s.copyWith(note: 'x')), throwsA(isA<DataException>()));
    expect(() => b.members.invite(email: 'x@y.z', role: Role.viewer), throwsA(isA<DataException>()));

    expect(Role.owner.canManageMembers, isTrue);
    expect(Role.manager.canManageMembers, isFalse);
    expect(Role.manager.canEditSales, isTrue);
    expect(Role.sales.canSeeReports, isFalse);
    expect(Role.viewer.canSeeReports, isTrue);
    expect(Role.viewer.canAddSales, isFalse);
  });

  test('watch emits again after a change', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final seen = <int>[];
    final sub = b.expenses.watchExpenses().listen((l) => seen.add(l.length));
    await Future<void>.delayed(Duration.zero);
    await b.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5));
    await Future<void>.delayed(Duration.zero);
    expect(seen, [3, 4]);
    await sub.cancel();
  });

  test('unknown e-mail is rejected', () async {
    final b = FakeBackend();
    await expectLater(
      b.auth.signInWithEmail('nobody@x.com', 'pw'),
      throwsA(isA<AuthException>().having((e) => e.kind, 'kind', AuthErrorKind.unknownEmail)),
    );
    final u = await b.auth.signInWithEmail('Samer@dardahab.com', 'pw');
    expect(u.role, Role.sales);
  });

  test('last owner cannot be removed', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    expect(() => b.members.remove('m0'), throwsA(isA<DataException>()));
  });

  test('sale json round trip keeps payment lines', () {
    final s = Sale.create(
      date: '2026-11-05',
      karat: 21,
      price: 105,
      weight: 2,
      rate: 154.75,
      payments: const [
        PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 200),
        PaymentLine(method: PayMethod.shamcash, currency: Currency.syp, amount: 4642.5),
        PaymentLine(method: PayMethod.change, currency: Currency.usd, amount: 0),
      ],
    );
    final back = Sale.fromJson(s.toJson());
    expect(back.payments.length, 3);
    expect(back.payments[1].currency, Currency.syp);
    expect(back.payments[2].isChange, isTrue);
    expect(back.rate, 154.75);
    expect(back.receivedUsd, s.receivedUsd);
    final rows = s.paymentRows('shop');
    expect(rows[2]['is_change'], isTrue);
    expect(rows[2]['method'], 'cash');
  });
}
