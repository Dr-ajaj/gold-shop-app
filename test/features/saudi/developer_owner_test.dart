/// His word (2026-12-27): the developer's account that also owns the shop sees
/// what the owner sees; the diamond tools sit in «أدوات إضافية» with no
/// package's name; devices are kept from the hub alone.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

const _daily = ['لوحة المالك', 'الأفرع'];

Future<void> _extras(WidgetTester t) async {
  await t.ensureVisible(find.byKey(const ValueKey('group_extra')));
  await settle(t);
  await t.tap(find.byKey(const ValueKey('group_extra')));
  await settle(t);
  for (final r in ['قيمة ذهبك الآن', 'ذهب التعويض', 'مبيعات المواسم']) {
    expect(find.byKey(ValueKey('row_$r')), findsOneWidget, reason: r);
  }
}

void main() {
  setUpAll(loadFonts);

  for (final visible in [true, false]) {
    testWidgets('developer who owns the shop, numbers ${visible ? 'shown' : 'hidden'}', (t) async {
      await pumpApp(t, port, branches: true, more: [
        currentUserProvider.overrideWithValue(const AppUser(id: 'u-both', email: 'both@demo.local', role: Role.owner, isDeveloper: true)),
        supportNumbersVisibleProvider.overrideWith((ref) => Stream.value(visible)),
      ]);
      await t.tap(find.byIcon(Icons.settings_outlined).first);
      await settle(t);
      await t.tap(find.byKey(const ValueKey('group_tools')));
      await settle(t);
      for (final r in _daily) {
        expect(find.byKey(ValueKey('row_$r')), visible ? findsOneWidget : findsNothing, reason: r);
      }
      expect(find.byKey(const ValueKey('group_extra')), visible ? findsOneWidget : findsNothing);
      if (visible) await _extras(t);
      expect(find.byKey(const ValueKey('group_diamond')), findsNothing);
      await t.ensureVisible(find.byKey(const ValueKey('group_team')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('group_team')));
      await settle(t);
      expect(find.byKey(const ValueKey('row_الأجهزة')), findsNothing);
    });
  }

  testWidgets('the shop owner: the same tools, and no devices row', (t) async {
    await pumpApp(t, port, branches: true);
    await t.tap(find.byIcon(Icons.settings_outlined).first);
    await settle(t);
    await t.tap(find.byKey(const ValueKey('group_tools')));
    await settle(t);
    for (final r in _daily) {
      expect(find.byKey(ValueKey('row_$r')), findsOneWidget, reason: r);
    }
    await _extras(t);
    await t.ensureVisible(find.byKey(const ValueKey('group_team')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('group_team')));
    await settle(t);
    expect(find.byKey(const ValueKey('row_الأجهزة')), findsNothing);
  });
}
