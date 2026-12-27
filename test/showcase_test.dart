import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/contracts.dart';
import 'package:gold_shop_app/data/fake/fake_backend.dart';
import 'package:gold_shop_app/data/showcase.dart';

void main() {
  tearDown(Showcase.stop);

  test('only the exact showcase e-mail + password match', () {
    expect(Showcase.matches(' DEMO@dardahab.demo ', Showcase.password), isTrue);
    expect(Showcase.matches(Showcase.email, 'x'), isFalse);
    expect(Showcase.matches('abdulrahman@dardahab.com', Showcase.password), isFalse);
  });

  test('opens the sample shop as owner, around the real today, without real names', () async {
    Showcase.start(now: DateTime(2027, 2, 10, 15));
    final d = Showcase.active.value!;
    expect(d.demo, isTrue);
    expect(d.auth.current.user?.role, Role.owner);
    expect(d.auth.current.user?.email, Showcase.email);
    final members = await d.members.watchMembers().first;
    expect(members.map((m) => '${m.email} ${m.displayName}').join(), isNot(contains('dardahab.com')));
    expect(members.map((m) => m.displayName).join(), isNot(contains('عبد الرحمن')));
    final sales = await d.sales.watchSales().first;
    expect(sales.map((s) => s.date), contains('2027-02-10'));
  });

  test('signing out returns to the real app', () async {
    Showcase.start();
    await pumpEventQueue(); // the app shows the shop first
    await Showcase.active.value!.auth.signOut();
    await pumpEventQueue();
    expect(Showcase.active.value, isNull);
  });

  test('tests and DEMO builds keep the original seed', () {
    final f = FakeBackend();
    expect(f.salesT['s4']!.date, '2026-11-05');
    expect(f.membersT['m0']!.email, 'abdulrahman@dardahab.com');
  });

  test('a trial copy: the sample shop with the real gold price, always open', () async {
    Showcase.trial = true;
    addTearDown(() {
      Showcase.trial = false;
      Showcase.stop();
    });
    Showcase.start(fetch: (_) async => '{"spot_usd_oz": 3110.34768}');
    final first = Showcase.active.value!;
    await pumpEventQueue();
    expect(first.branches, isNotNull, reason: 'the branches are a tool of real shops now');
    expect(first.prices.current.gold[24]!.usdBuy, 100);
    expect(first.prices.current.fx, isNull);
    await first.auth.signOut();
    await pumpEventQueue();
    expect(Showcase.active.value, isNotNull);
    expect(Showcase.active.value, isNot(same(first)));
  });
}
