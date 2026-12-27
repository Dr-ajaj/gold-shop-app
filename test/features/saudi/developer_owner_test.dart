/// His word (2026-12-27): the developer's account that also owns the shop sees
/// what the owner sees; the diamond tools sit in «أدوات المحل» with no
/// package's name; devices are kept from the hub alone.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

const _owners = ['ميزان الثروة', 'الدرع الذهبي', 'لوحة المالك', 'الأفرع', 'بوصلة المواسم'];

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
      for (final r in _owners) {
        expect(find.byKey(ValueKey('row_$r')), visible ? findsOneWidget : findsNothing, reason: r);
      }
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
    for (final r in _owners) {
      expect(find.byKey(ValueKey('row_$r')), findsOneWidget, reason: r);
    }
    await t.ensureVisible(find.byKey(const ValueKey('group_team')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('group_team')));
    await settle(t);
    expect(find.byKey(const ValueKey('row_الأجهزة')), findsNothing);
  });
}
