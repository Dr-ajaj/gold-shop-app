import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/src/app.dart';
import 'package:gold_shop_app/src/config/shop_config.dart';
import 'package:gold_shop_app/src/providers.dart';
import 'package:gold_shop_app/src/router/app_router.dart';
import 'package:gold_shop_app/src/router/routes.dart';

void main() {
  final shop = ShopConfig.fromJson(
    'dar_dahab',
    (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
  );

  test('shop.json of customer #1', () {
    expect(shop.nameAr, 'دار دهب');
    expect(shop.customerNo, 1);
    expect(shop.supabaseUrl, 'https://llzpjbbgmauobyykajtg.supabase.co');
    expect(shop.hasBackend, isFalse); // no anon key without --dart-define
    expect(shop.colors.primary.toARGB32(), 0xFFC9A44A);
  });

  testWidgets('tabs switch between placeholder screens', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [shopConfigProvider.overrideWithValue(shop)],
        child: GoldShopApp(router: buildRouter(initialLocation: Routes.main)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('بيع'), findsOneWidget);
    expect(find.text('المبيعات'), findsOneWidget);
    await tester.tap(find.text('شراء'));
    await tester.pumpAndSettle();
    expect(find.text('المشتريات'), findsOneWidget);
    for (final t in ['التقارير', 'الزبائن', 'الإعدادات']) {
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
      expect(find.text(t), findsNWidgets(2), reason: t); // tab label + title
    }
  });
}
