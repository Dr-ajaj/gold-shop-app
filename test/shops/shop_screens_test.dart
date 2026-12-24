/// A customer's own screens (`ShopScreens`): only what they changed differs.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/shops/registry.dart';
import 'package:gold_shop_app/shops/shop_screens.dart';
import 'package:material_ui/material_ui.dart';

class _NoBio implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

class _MyHome extends ConsumerWidget {
  const _MyHome();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Scaffold(body: Text('عدد المبيعات ${ref.watch(allSalesProvider).value?.length ?? 0}', key: const ValueKey('myHome')));
}

void main() {
  Future<FakeBackend> pump(WidgetTester t, ShopScreens screens, {Map<String, Object?> cfg = const {}}) async {
    t.view.physicalSize = const Size(420, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final f = FakeBackend(signedInAs: Role.owner);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(ShopConfig.fromJson('dar_dahab', {'name_ar': 'محل', ...cfg})),
          dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
          biometricProvider.overrideWithValue(_NoBio()),
          appVersionProvider.overrideWithValue('1.2.6'),
          updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
        ],
        child: GoldShopApp(router: buildRouter(auth: f.auth, screens: screens)),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
    return f;
  }

  test('no shop has its own screens yet', () => expect(shopScreens(), same(ShopScreens.template)));

  testWidgets('own home, same data; the other tabs stay the template', (t) async {
    final f = await pump(t, const ShopScreens(home: _MyHome.new));
    expect(find.text('عدد المبيعات ${f.salesT.values.where((s) => s.deletedAt == null).length}'), findsOneWidget);
    expect(find.byType(SalesScreen), findsNothing);
    await t.tap(find.descendant(of: find.byType(BottomNav), matching: find.text('الزبائن')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(CustomersScreen), findsOneWidget);
  });

  testWidgets('own bottom bar switches the same tabs', (t) async {
    await pump(
      t,
      ShopScreens(
        bottomNav: ({required tabs, required index, required onTap, required locked}) => SizedBox(
          height: 50,
          child: Row(children: [for (final (i, x) in tabs.indexed) Expanded(child: InkWell(key: ValueKey('tab$i'), onTap: () => onTap(i), child: Text(i == index ? '[${x.label}]' : x.label)))]),
        ),
      ),
    );
    expect(find.byType(BottomNav), findsNothing);
    expect(find.text('[الرئيسية]'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('tab2')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('[الزبائن]'), findsOneWidget);
  });

  testWidgets('logo in gold by default, in its own colours when asked', (t) async {
    await pump(t, ShopScreens.template);
    expect(find.descendant(of: find.byType(GoldLogo), matching: find.byType(ShaderMask)), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await pump(t, ShopScreens.template, cfg: {'logo_gold': false});
    expect(find.byType(GoldLogo), findsWidgets);
    expect(find.descendant(of: find.byType(GoldLogo), matching: find.byType(ShaderMask)), findsNothing);
  });

  test('names: the phone name falls back to the shop name', () {
    expect(ShopConfig.fromJson('a', const {'name_ar': 'أ'}).appName, 'أ');
    expect(ShopConfig.fromJson('a', const {'name_ar': 'أ', 'display_name': 'ب'}).appName, 'ب');
  });
}
