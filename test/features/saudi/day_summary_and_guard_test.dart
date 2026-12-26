/// The owner's end of day page and the wrong-price question, in the app itself.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/settings/pages/day_summary_page.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

void main() {
  testWidgets('owner switches the day summary off from the settings', (t) async {
    final c = await pumpApp(t, port);
    await t.tap(find.byIcon(Icons.settings_outlined).first);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('group_tools')));
    await settle(t);
    final row = find.byKey(const ValueKey('row_رسالة نهاية اليوم'));
    await t.ensureVisible(row);
    await settle(t);
    await t.tap(row);
    await settle(t);
    expect(find.byType(DaySummaryPage), findsOneWidget);
    await t.tap(find.byType(Switch));
    await settle(t);
    expect((await c.read(daySummaryProvider)!.read()).enabled, isFalse);
  });

  testWidgets('a price far from today asks before saving', (t) async {
    final c = await pumpApp(t, port);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await settle(t);
    final fields = find.byType(EditableText);
    await t.enterText(fields.at(0), '100');
    await t.enterText(fields.at(1), '5');
    await settle(t);
    // The amount received, so that only the price is unusual.
    await t.enterText(find.byType(EditableText).at(2), '500');
    await settle(t);
    final save = find.text('حفظ').last;
    await t.ensureVisible(save);
    await settle(t);
    await t.tap(save);
    await settle(t);
    expect(find.text('تحقّق من السعر'), findsOneWidget);
  });
}
