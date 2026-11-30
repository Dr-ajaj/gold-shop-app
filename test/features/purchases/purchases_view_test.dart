import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('شراء segment shows the month comparison of the seed', (tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    addTearDown(tester.view.reset);
    final shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});
    final c = ProviderContainer(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildTheme(shop.colors),
          home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SalesScreen())),
        ),
      ),
    );
    c.read(mainSegmentProvider.notifier).set(MainSegment.buy);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    // sold 18.92 g, bought 19.5 g → +0.5800
    expect(find.text('18.9200'), findsOneWidget);
    expect(find.text('19.5000'), findsOneWidget);
    expect(find.text('+0.5800 غ'), findsOneWidget);
    expect(find.text('+ شراء جديد'), findsOneWidget);
  });
}
