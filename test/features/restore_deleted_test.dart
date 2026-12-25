import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/activity_logic.dart';

void main() {
  test('owner brings a deleted expense back, once', () async {
    final fake = FakeBackend(signedInAs: Role.owner, clock: FixedDayClock(DateTime(2026, 12, 25)));
    final e = await fake.expenses.add(Expense.create(date: '2026-12-25', category: 'أخرى', amountUsd: 8));
    await fake.expenses.delete(e.id);
    final open = restorableEntries(fake.activityT, fake.clock.now());
    expect(open, hasLength(1));
    await fake.activity.restore(open.single);
    expect(fake.expensesT.containsKey(e.id), isTrue);
    expect(restorableEntries(fake.activityT, fake.clock.now()), isEmpty);
  });

  test('three days, then no button', () {
    final at = DateTime(2026, 12, 25);
    final line = ActivityEntry(id: 'l', at: at, action: ActivityAction.delete, entity: 'sales', entityId: 's');
    expect(restorableEntries([line], at.add(const Duration(days: 2, hours: 23))), {'l'});
    expect(restorableEntries([line], at.add(const Duration(days: 3))), isEmpty);
  });
}
