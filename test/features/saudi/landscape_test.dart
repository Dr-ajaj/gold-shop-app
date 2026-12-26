import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/desktop_panel.dart';
import 'package:gold_shop_app/app/side_rail.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('sideways: the bar is on the right and every section is two panes', (t) async {
    await pumpApp(t, land);
    expect(find.byType(BottomNav), findsNothing);
    final rail = t.getRect(find.byType(SideRail));
    expect(rail.right, land.width);
    expect(rail.width, SideRail.width);
    for (final icon in [Icons.bar_chart_outlined, Icons.people_outline, Icons.handyman_outlined, Icons.settings_outlined, Icons.home_outlined]) {
      expect(find.byType(LandPanes), findsOneWidget);
      await t.tap(find.descendant(of: find.byType(SideRail), matching: find.byIcon(icon)));
      await settle(t);
    }
    expect(find.byType(LandPanes), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('every workshop section is two panes too', (t) async {
    await pumpApp(t, land);
    await t.tap(find.byIcon(Icons.handyman_outlined));
    await settle(t);
    for (final s in ['التفصيل', 'الإصلاح', 'الورش']) {
      await t.tap(find.text(s).first);
      await settle(t);
      expect(find.byType(LandPanes), findsOneWidget);
    }
  });

  testWidgets('settings: a group shows its rows beside it', (t) async {
    await pumpApp(t, land);
    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    expect(find.byKey(const ValueKey('row_المخزون')), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('groupPick_app')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('groupPick_app')));
    await settle(t);
    expect(find.byKey(const ValueKey('row_المخزون')), findsNothing);
    expect(find.byKey(const ValueKey('row_العملة')), findsOneWidget);
  });

  testWidgets('turning the phone keeps the sale being typed, and the field stays above the keyboard', (t) async {
    final c = await pumpApp(t, port);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await settle(t);
    await t.enterText(find.byType(TextField).at(1), '7.25');
    t.view.physicalSize = land * 2;
    await settle(t);
    expect(find.byType(SideRail), findsOneWidget);
    final field = find.widgetWithText(TextField, '7.25').first;
    await t.showKeyboard(field);
    t.view.viewInsets = const FakeViewPadding(bottom: 400);
    await settle(t);
    expect(t.getRect(field).bottom, lessThanOrEqualTo(land.height - 200));
    expect(t.getRect(field).top, greaterThanOrEqualTo(0));
    t.view.viewInsets = FakeViewPadding.zero;
    t.view.physicalSize = port * 2;
    await settle(t);
    expect(find.byType(BottomNav), findsOneWidget);
    expect(find.widgetWithText(TextField, '7.25'), findsWidgets);
  });

  testWidgets('the camera cut-out: bar and panes stay clear of it', (t) async {
    await pumpApp(t, land);
    t.view.padding = const FakeViewPadding(right: 80);
    await settle(t);
    expect(t.getRect(find.byType(SideRail)).width, SideRail.width + 40);
    expect(t.getRect(find.byIcon(Icons.home_rounded)).right, lessThan(land.width - 40));
    t.view.padding = const FakeViewPadding(left: 80);
    await settle(t);
    expect(t.getRect(find.byType(LandPanes)).left, 40);
  });

  testWidgets('switch closed, a tablet, and another shop keep the layout they had', (t) async {
    final f = FakeBackend(signedInAs: Role.owner, openTools: true);
    f.features.apply({'open': <String>[], 'known': [Features.landscape]}, now: DateTime.now());
    await pumpApp(t, land, backend: f);
    expect(find.byType(SideRail), findsNothing);
    expect(find.byType(BottomNav), findsOneWidget);
    t.view.physicalSize = const Size(1180, 820) * 2;
    await settle(t);
    expect(find.byType(DesktopSidePanel), findsOneWidget);
  });
  testWidgets('Dar Dahab sideways is as before', (t) async {
    await pumpApp(t, land, saudi: false);
    expect(find.byType(SideRail), findsNothing);
    expect(find.byType(BottomNav), findsOneWidget);
    t.view.physicalSize = const Size(1010, 450) * 2;
    await settle(t);
    expect(find.byType(DesktopSidePanel), findsOneWidget);
  });
}
