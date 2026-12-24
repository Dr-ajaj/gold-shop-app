import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/pages/about_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

Future<void> pumpAs(WidgetTester t, Role role, Widget screen) async {
  await t.binding.setSurfaceSize(const Size(500, 1400));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: role))),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        locale: const Locale('ar'),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

void main() {

  testWidgets('owner sees three collapsed groups and expands one', (t) async {
    await pumpAs(t, Role.owner, const SettingsScreen());
    for (final g in ['tools', 'team', 'app']) {
      expect(find.byKey(ValueKey('groupHeader_$g')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('row_المخزون')), findsNothing); // collapsed
    await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('row_المخزون')), findsOneWidget);
    expect(find.byKey(const ValueKey('row_إغلاق الصندوق اليومي')), findsOneWidget);
  });

  testWidgets('sales and viewer roles do not get the settings groups', (t) async {
    for (final r in [Role.sales, Role.viewer]) {
      await pumpAs(t, r, const SettingsScreen());
      expect(find.byKey(const ValueKey('noSettings')), findsOneWidget, reason: '$r');
      expect(find.byKey(const ValueKey('groupHeader_tools')), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('customers: viewer cannot add, owner can; search filters', (t) async {
    await pumpAs(t, Role.viewer, const CustomersScreen());
    expect(find.byKey(const ValueKey('cAdd')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await pumpAs(t, Role.owner, const CustomersScreen());
    expect(find.byKey(const ValueKey('cAdd')), findsOneWidget);
    expect(find.textContaining('أبو خالد'), findsWidgets);
    await t.enterText(find.byKey(const ValueKey('cSearch')), 'سامر');
    await t.pump();
    expect(find.textContaining('أبو خالد'), findsNothing);
  });

  testWidgets('about: تحقق من التحديثات shows the soft coming-soon hint when up to date, error when offline', (t) async {
    Future<void> pump(JsonFetcher f) async {
      await t.binding.setSurfaceSize(const Size(500, 1400));
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            updateCheckerProvider.overrideWithValue(UpdateChecker(platformKey: 'android', fetch: f)),
          ],
          child: MaterialApp(
            theme: buildTheme(shop.colors),
            locale: const Locale('ar'),
            builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
            home: const Scaffold(body: AboutPage()),
          ),
        ),
      );
      await t.pump();
    }

    await pump((_) async => '{"version":"1.0.0","platforms":{"android":{"version":"1.0.0"}},"coming_soon":["ميزة س"]}');
    expect(find.byKey(const ValueKey('comingSoonTitle')), findsNothing);
    await t.tap(find.byKey(const ValueKey('aboutCheck')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('aboutUpToDate')), findsOneWidget);
    expect(find.text('نعمل على ميزات جديدة ستتوفر قريباً:'), findsOneWidget);
    expect(find.text('• ميزة س'), findsOneWidget);
    await t.pumpWidget(const SizedBox());

    await pump((_) async => throw Exception('offline'));
    await t.tap(find.byKey(const ValueKey('aboutCheck')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('aboutCheckError')), findsOneWidget);
    expect(find.byKey(const ValueKey('comingSoonTitle')), findsNothing);
  });
}
