import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/reports/report_stats.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../export/seed.dart';

void main() {
  test('month report of the seed', () async {
    final d = await seedData();
    final r = monthReport(d, '2026-11');
    expect(f4(r.net), '2.2517');
    expect(f2(r.grossProfit), '250.69');
    expect(f2(r.expenses), '67.00');
    expect(f2(r.profitAfterExpenses), '183.69');
    expect(r.karats.single.karat, 21);
    expect(lastSixMonths(d, '2026-11').length, 6);
    expect(ymShift('2026-01', -1), '2025-12');
  });

  testWidgets('reports tab renders the summary', (tester) async {
    final shop = testShop();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(shop),
          dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
        ],
        child: MaterialApp(
          theme: buildTheme(shop.colors),
          locale: const Locale('ar'),
          home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: ReportsScreen())),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('الربح بعد خصم المصاريف \$'), findsOneWidget);
    expect(find.textContaining('2.2517', findRichText: true), findsWidgets);
  });
}
