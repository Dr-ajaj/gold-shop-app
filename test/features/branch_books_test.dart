import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/owner_panel.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:gold_shop_app/features/settings/pages/cash_close_page.dart';
import 'package:gold_shop_app/features/settings/pages/expenses_page.dart';
import 'package:gold_shop_app/features/storage/backup_data.dart';
import 'package:gold_shop_app/features/workshop/workshop_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Expenses, the cash close, scrap, workshops and orders of each branch, and of
/// all together for the owner.
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل'});
const _a = BranchStore.olaya, _b = BranchStore.malaz;

Future<void> _pump(WidgetTester t, FakeBackend b, Widget page) async {
  await t.binding.setSurfaceSize(const Size(420, 2400));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(ProviderScope(
    overrides: [shopConfigProvider.overrideWithValue(_shop), dataBackendProvider.overrideWithValue(DataBackend.fake(b))],
    child: MaterialApp(
      theme: buildTheme(_shop.colors),
      builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
      home: Scaffold(body: page),
    ),
  ));
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

FakeBackend _demo([Role role = Role.owner]) => FakeBackend(signedInAs: role, showcase: true, openTools: true);

void main() {
  test('what is written on a branch\'s screen is that branch\'s; together shows both', () async {
    final f = _demo(), s = f.branches!, day = f.clock.today();
    f.expensesT.clear();
    f.closesT.clear();
    for (final (id, usd) in [(_a, 10.0), (_b, 25.0)]) {
      s.show(id);
      await f.expenses.add(Expense.create(date: day, category: 'إيجار', amountUsd: usd, note: ''));
      await f.cashCloses.add(CashClose.create(date: day, expected: {'cash_sar': usd}, counted: {'cash_sar': usd}));
      await f.scrap.add(ScrapPurchase.create(date: day, karat: 21, goldPrice: 100, mode: ScrapDiscount.values.first, discount: 1, weight: usd));
      final w = await f.workshops.saveWorkshop(Workshop(id: newId(), name: 'ورشة $id'));
      await f.workshops.addMove(WorkshopMove(id: newId(), workshopId: w.id, date: day, kind: MoveKind.goldOut, karat: 21, weight: usd));
      await f.orders.save(ShopOrder(id: newId(), kind: OrderKind.custom, date: day, title: 'طلب $id'));
    }
    Future<double> spent() async => (await f.expenses.watchExpenses().first).fold<double>(0, (x, e) => x + e.amountUsd);
    Future<int> named(String x) async => [
      for (final w in await f.workshops.watchWorkshops().first) w.name,
      for (final o in await f.orders.watchOrders(OrderKind.custom).first) o.title,
    ].where((n) => n.endsWith(' $x')).length;
    s.show(_a);
    expect((await spent(), await named(_a), await named(_b)), (10, 2, 0));
    expect((await f.scrap.watchScrap().first).any((x) => x.weight == 25), isFalse);
    expect((await f.workshops.watchMoves().first).any((m) => m.weight == 25), isFalse);
    expect((await f.cashCloses.watchForDate(day).first)!.counted['cash_sar'], 10);
    s.show(_b);
    expect((await spent(), await named(_a), await named(_b)), (25, 0, 2));
    expect((await f.cashCloses.watchForDate(day).first)!.counted['cash_sar'], 25);
    s.show(null);
    expect((await spent(), await named(_a), await named(_b)), (35, 2, 2));
    expect(await f.cashCloses.watchCloses(range: DateRange.day(day)).first, hasLength(2));
  });

  test('a debt paid back enters the drawer of the customer\'s branch', () async {
    final f = _demo(), s = f.branches!;
    f.debtPaymentsT.clear();
    final c = f.customersT.keys.firstWhere((id) => s.of(id) == _b);
    await f.customers.addDebtPayment(DebtPayment(id: newId(), customerId: c, amountUsd: 5, paidAt: f.clock.now()));
    s.show(_a);
    expect(await f.customers.watchAllDebtPayments().first, isEmpty);
    s.show(_b);
    expect(await f.customers.watchAllDebtPayments().first, hasLength(1));
  });

  testWidgets('the cash close: together shows how each stands, and closing is by branch', (t) async {
    final f = _demo(), s = f.branches!, day = f.clock.today();
    f.closesT.clear();
    await _pump(t, f, const CashClosePage());
    expect(find.byKey(const ValueKey('cashTogether')), findsOneWidget);
    expect(find.text('لم يُغلق'), findsNWidgets(2));
    expect(find.text('إغلاق الصندوق'), findsNothing);
    await t.tap(find.byKey(const ValueKey('cashOf_$_b')));
    await _settle(t);
    expect(s.view, _b);
    await t.enterText(find.byType(TextField).first, '12');
    await t.pump();
    // Another branch starts empty: what was typed was not for it.
    s.show(_a);
    await _settle(t);
    expect(find.text('12'), findsNothing);
    s.show(_b);
    await _settle(t);
    expect(find.text('12'), findsOneWidget);
    await t.tap(find.text('إغلاق الصندوق'));
    await _settle(t);
    expect(f.closesT.values.single.date, day);
    expect(s.of(f.closesT.keys.single), _b);
    s.show(null);
    await _settle(t);
    expect(find.text('لم يُغلق'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('expenses together stand under their branch, and say where a new one goes', (t) async {
    final f = _demo(), s = f.branches!, day = f.clock.today();
    f.expensesT.clear();
    for (final id in [_a, _b]) {
      s.show(id);
      await f.expenses.add(Expense.create(date: day, category: 'إيجار', amountUsd: 10, note: 'مصروف $id'));
    }
    s.show(null);
    await _pump(t, f, const ExpensesPage());
    expect(find.textContaining(' · مصروف ', findRichText: true), findsNWidgets(2));
    expect(find.byKey(const ValueKey('branchWrites')), findsOneWidget);
    s.show(_b);
    await _settle(t);
    expect(find.textContaining('مصروف $_b', findRichText: true), findsOneWidget);
    expect(find.textContaining('مصروف $_a', findRichText: true), findsNothing);
    expect(find.byKey(const ValueKey('branchWrites')), findsNothing);
  });

  testWidgets('reports, workshops and the owner\'s panel offer the branches', (t) async {
    final f = _demo();
    for (final page in [const ReportsScreen(), const WorkshopScreen(), const OwnerPanelPage()]) {
      await _pump(t, f, page);
      expect(find.byKey(const ValueKey('branchPicker')), findsOneWidget, reason: '$page');
    }
    expect(find.byKey(const ValueKey('ownerExpenses')), findsOneWidget);
  });

  testWidgets('a manager sees his branch without a choice', (t) async {
    final f = _demo(Role.manager);
    await _pump(t, f, const CashClosePage());
    expect(find.byKey(const ValueKey('branchPicker')), findsNothing);
    expect(find.text('إغلاق الصندوق'), findsOneWidget);
  });

  testWidgets('a full copy holds every branch, whichever is on the screen', (t) async {
    final f = _demo(), s = f.branches!;
    s.show(_b);
    late WidgetRef ref;
    await _pump(t, f, Consumer(builder: (_, r, _) {
      ref = r;
      r.watch(branchesProvider);
      return const SizedBox();
    }));
    final copy = await t.runAsync(() => collectBackup(ref, shopName: 'محل'));
    expect(copy!.tables.first.rows, hasLength(f.salesT.values.where((x) => !x.isDeleted).length));
    expect(s.view, _b);
  });
}
