/// The side rail's fold button and its «المعروضات» / «المخزون», and the
/// date and net in the home header (Saudi app; Dar Dahab unchanged).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/desktop_panel.dart';
import 'package:gold_shop_app/app/rail_prefs.dart';
import 'package:gold_shop_app/app/side_rail.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/pieces_page.dart';
import 'package:gold_shop_app/features/sales/widgets/home_header.dart' show MonthNetBar;
import 'package:gold_shop_app/features/sales/widgets/period_chips.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

const desktop = Size(1440, 900);

List<String> labels(WidgetTester t, Finder rail) => [
  for (final e in find.descendant(of: rail, matching: find.byType(Text)).evaluate()) (e.widget as Text).data ?? '',
];

void main() {
  setUp(() => RailPrefs.collapsed.value = false);

  testWidgets('desktop: المعروضات and المخزون under العملاء; they open on الإعدادات and light up', (t) async {
    await pumpApp(t, desktop);
    final panel = find.byType(DesktopSidePanel);
    final l = labels(t, panel).where((s) => ['الرئيسية', 'التقارير', 'العملاء', 'المعروضات', 'المخزون', 'الورشة', 'الإعدادات'].contains(s)).toList();
    expect(l, ['الرئيسية', 'التقارير', 'العملاء', 'المعروضات', 'المخزون', 'الورشة', 'الإعدادات']);

    await t.tap(find.descendant(of: panel, matching: find.text('المعروضات')));
    await settle(t);
    expect(find.byType(PiecesPage), findsOneWidget);
    final rail = t.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.selectedIndex, 3);

    // Opened from الرئيسية: its back names الرئيسية and goes there.
    await t.tap(find.descendant(of: find.byType(PiecesPage), matching: find.text('الرئيسية')));
    await settle(t);
    expect(find.byType(PiecesPage), findsNothing);
    expect(t.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 0);

    // Opened from الإعدادات: back goes to الإعدادات, which lights up again.
    await t.tap(find.descendant(of: panel, matching: find.text('الإعدادات')));
    await settle(t);
    await t.tap(find.descendant(of: panel, matching: find.text('المخزون')));
    await settle(t);
    expect(find.byType(StockPage), findsOneWidget);
    expect(t.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 4);
    await t.tap(find.descendant(of: find.byType(StockPage), matching: find.text('الإعدادات')));
    await settle(t);
    expect(find.byType(StockPage), findsNothing);
    expect(t.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 6);

    await t.tap(find.descendant(of: panel, matching: find.text('المخزون')));
    await settle(t);
    expect(find.byType(StockPage), findsOneWidget);
    expect(t.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 4);

    // Home from the rail, then back to the stock page from home.
    await t.tap(find.descendant(of: panel, matching: find.text('الرئيسية')));
    await settle(t);
    expect(t.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 0);
    await t.tap(find.descendant(of: panel, matching: find.text('المعروضات')));
    await settle(t);
    expect(find.byType(PiecesPage), findsOneWidget);
    expect(find.byType(StockPage), findsNothing);
  });

  testWidgets('desktop: the edge button folds the rail to icons and opens it again', (t) async {
    await pumpApp(t, desktop);
    double width() => t.getSize(find.byType(NavigationRail)).width;
    expect(width(), DesktopSidePanel.width);
    await t.tap(find.byKey(const ValueKey('railFold')));
    await settle(t);
    expect(RailPrefs.collapsed.value, isTrue);
    expect(t.widget<NavigationRail>(find.byType(NavigationRail)).extended, isFalse);
    expect(width(), DesktopSidePanel.collapsedWidth);
    await t.tap(find.byKey(const ValueKey('railFold')));
    await settle(t);
    expect(RailPrefs.collapsed.value, isFalse);
    expect(width(), DesktopSidePanel.width);
  });

  testWidgets('phone: sideways the rail has them, upright the bottom bar does not', (t) async {
    await pumpApp(t, land);
    final rail = find.byType(SideRail);
    expect(labels(t, rail), containsAllInOrder(['العملاء', 'المعروضات', 'المخزون', 'الورشة']));
    await t.tap(find.descendant(of: rail, matching: find.text('المخزون')));
    await settle(t);
    expect(find.byType(StockPage), findsOneWidget);
    // The phone's «رجوع» goes back to الرئيسية, where it was opened from.
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.byType(StockPage), findsNothing);
    expect(t.widget<SideRail>(rail).index, 0);

    await pumpApp(t, port);
    expect(labels(t, find.byType(BottomNav)), isNot(contains('المعروضات')));
    expect(labels(t, find.byType(BottomNav)), isNot(contains('المخزون')));
  });

  testWidgets('home header: the date opens the picker, the net the month summary', (t) async {
    await pumpApp(t, port);
    expect(find.byKey(const ValueKey('periodDate')), findsOneWidget);
    // The old «اليوم» field is gone from the summary card.
    expect(find.bySemanticsLabel('اليوم'), findsNothing);
    // No month bar in the Saudi base app: the header carries the date and net.
    expect(find.byType(MonthNetBar), findsNothing);

    await t.tap(find.byKey(const ValueKey('periodDate')));
    await settle(t);
    expect(find.byType(DatePickerDialog).evaluate().isNotEmpty || find.byType(Dialog).evaluate().isNotEmpty, isTrue);
    await t.tapAt(const Offset(10, 10));
    await settle(t);

    await t.tap(find.byKey(const ValueKey('periodNet')));
    await settle(t);
    expect(find.byKey(const ValueKey('monthSummary')), findsOneWidget);
    expect(find.byKey(const ValueKey('monthSummaryNet')), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await settle(t);

    expect(find.byKey(const ValueKey('monthSummary')), findsNothing);
  });

  testWidgets('no month bar in يومي or شهري: the header carries the date and its net', (t) async {
    await pumpApp(t, desktop);
    expect(find.byType(MonthNetBar), findsNothing);
    expect(find.byKey(const ValueKey('periodNet')), findsOneWidget);
    await t.tap(find.text('شهري'));
    await settle(t);
    expect(find.byType(MonthNetBar), findsNothing);
    expect(find.byKey(const ValueKey('periodNet')), findsOneWidget);
    await t.tap(find.text('يومي'));
    await settle(t);
    expect(find.byType(MonthNetBar), findsNothing);
  });

  testWidgets('Dar Dahab: no rail pages, no fold button, the date stays in the card', (t) async {
    await pumpApp(t, desktop, saudi: false);
    expect(find.byKey(const ValueKey('railFold')), findsNothing);
    expect(find.descendant(of: find.byType(DesktopSidePanel), matching: find.text('المخزون')), findsNothing);
    expect(find.byKey(const ValueKey('periodDate')), findsNothing);
    expect(find.byType(MonthNetBar), findsOneWidget);
  });

  test('month money: exchanges on their own line, deleted and returned left out', () {
    Sale sale(double usd, {String? ex, bool gone = false}) =>
        Sale.create(date: '2026-12-02', karat: 21, price: 100, weight: 1, payments: const [], rate: 1, exchangeId: ex).copyWith(receivedUsd: usd, deletedAt: gone ? () => DateTime(2026) : null);
    Purchase buy(double usd, {String? ex}) => Purchase.create(date: '2026-12-02', karat: 21, price: usd, weight: 1, total: usd, exchangeId: ex);
    final m = monthMoney(
      sales: [sale(1000), sale(500), sale(900, ex: 'x'), sale(77, gone: true)],
      purchases: [buy(300), buy(600, ex: 'x')],
      orders: [
        ShopOrder.create(kind: OrderKind.repair, date: '2026-12-03', title: 'خاتم', price: 40, deposit: 10),
        ShopOrder.create(kind: OrderKind.custom, date: '2026-12-04', title: 'طوق', deposit: 200, price: 2000),
      ],
    );
    expect(m.sales, 1500);
    expect(m.salesN, 2);
    expect(m.purchases, 300);
    expect(m.exchange, 300);
    expect(m.exchangeN, 1);
    expect(m.workshop, 240);
    expect(m.net, 1500 - 300 + 300 + 240);
  });
}
