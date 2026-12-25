import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/owner_panel.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

/// «لوحة المالك»: every branch together or one, for the owner alone.
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل'});

Future<void> _pump(WidgetTester t, FakeBackend b, Widget page) async {
  await t.binding.setSurfaceSize(const Size(420, 1800));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
      lockStoreProvider.overrideWithValue(InMemoryLockStore()),
    ],
    child: MaterialApp(
      theme: buildTheme(_shop.colors),
      builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
      home: Scaffold(body: page),
    ),
  ));
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 100));
}

FakeBackend _demo([Role role = Role.owner]) => FakeBackend(signedInAs: role, showcase: true, openTools: true);

void main() {
  testWidgets('all branches, then one: the count follows and the branch card goes', (t) async {
    final b = _demo(), br = b.branches!;
    final ym = b.clock.today().substring(0, 7);
    int count(String? id) => b.salesT.values.where((s) => s.counts && s.date.startsWith(ym) && (id == null || br.of(s.id) == id)).length;
    await _pump(t, b, const OwnerPanelPage());
    expect(find.text('${count(null)}'), findsOneWidget);
    final card = find.byKey(const ValueKey('ownerBranches'));
    for (final e in BranchStore.names.entries) {
      expect(find.descendant(of: card, matching: find.textContaining('${e.value} · ${count(e.key)} عملية', findRichText: true)), findsOneWidget);
    }
    br.show(BranchStore.malaz);
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('${count(BranchStore.malaz)}'), findsOneWidget);
    expect(card, findsNothing);
  });

  for (final (role, n) in [(Role.owner, 1), (Role.manager, 0)]) {
    testWidgets('the settings row: ${role.name}', (t) async {
      await _pump(t, _demo(role), const SettingsScreen());
      await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('row_لوحة المالك')), findsNWidgets(n));
    });
  }

  testWidgets('a manager who gets to the page sees nothing', (t) async {
    await _pump(t, _demo(Role.manager), const OwnerPanelPage());
    expect(find.byKey(const ValueKey('ownerStock')), findsNothing);
  });

  testWidgets('a shop without branches has no row', (t) async {
    await _pump(t, FakeBackend(signedInAs: Role.owner), const SettingsScreen());
    await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('row_لوحة المالك')), findsNothing);
  });
}
