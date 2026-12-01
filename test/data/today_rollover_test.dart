import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Clock the test can move forward (e.g. across midnight).
class _MovableClock implements AppClock {
  _MovableClock(this.t);
  DateTime t;
  @override
  DateTime now() => t;
}

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

ProviderContainer _container(_MovableClock clock) => ProviderContainer(
  overrides: [
    shopConfigProvider.overrideWithValue(_shop),
    dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(clock: clock, signedInAs: Role.owner))),
  ],
);

void main() {
  test('today rolls over at midnight', () {
    final clock = _MovableClock(DateTime(2026, 11, 5, 23, 59, 30));
    final c = _container(clock);
    addTearDown(c.dispose);
    expect(c.read(todayProvider), '2026-11-05');

    clock.t = DateTime(2026, 11, 6, 0, 0, 1);
    c.read(todayProvider.notifier).refresh(); // what the midnight timer / resume does
    expect(c.read(todayProvider), '2026-11-06');
  });

  test('selected day follows the new today when it was today', () {
    final clock = _MovableClock(DateTime(2026, 11, 5, 23, 59));
    final c = _container(clock);
    addTearDown(c.dispose);
    expect(c.read(selDateProvider), '2026-11-05');

    clock.t = DateTime(2026, 11, 6, 0, 0, 1);
    c.read(todayProvider.notifier).refresh();
    expect(c.read(selDateProvider), '2026-11-06');
  });

  test('a manually picked day is kept across midnight', () {
    final clock = _MovableClock(DateTime(2026, 11, 5, 23, 59));
    final c = _container(clock);
    addTearDown(c.dispose);
    c.read(selDateProvider.notifier).set('2026-11-02');

    clock.t = DateTime(2026, 11, 6, 0, 0, 1);
    c.read(todayProvider.notifier).refresh();
    expect(c.read(selDateProvider), '2026-11-02');
    expect(c.read(todayProvider), '2026-11-06');
  });

  testWidgets('new sale form defaults to the fresh today', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    final clock = _MovableClock(DateTime(2026, 11, 5, 23, 59));
    final c = _container(clock);
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildTheme(_shop.colors),
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SalesScreen())),
        ),
      ),
    );
    await tester.pump();

    // Past midnight, before any timer/resume refresh: the form must still use the new day.
    clock.t = DateTime(2026, 11, 6, 0, 0, 5);
    c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('بيع جديد'), findsOneWidget);
    expect(find.text('2026-11-06'), findsWidgets);
  });
}
