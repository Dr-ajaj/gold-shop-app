import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/workshop/workshop_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Locked tools stay visible in their normal look with a small tilted lock
/// (decision 2026-12-14). With no tool opened for the shop, both show locked.
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

ProviderContainer _container({Set<String> open = const {}}) {
  final c = ProviderContainer(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner))),
      openFeaturesProvider.overrideWith((_) => Stream.value(open)),
    ],
  );
  c.listen(allPurchasesProvider, (_, _) {});
  c.listen(openFeaturesProvider, (_, _) {});
  return c;
}

Widget _app(ProviderContainer c, Widget body) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    theme: buildTheme(_shop.colors),
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: body)),
  ),
);

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _openBuyForm(WidgetTester t, ProviderContainer c) async {
  t.view.physicalSize = const Size(1200, 4000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app(c, const SalesScreen()));
  await t.pump();
  c.read(mainSegmentProvider.notifier).set(MainSegment.buy);
  c.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
  await _settle(t);
}

void main() {
  testWidgets('الكسر: same label with a small lock; a tap says it is locked; the form is unchanged', (t) async {
    final c = _container();
    addTearDown(c.dispose);
    await _openBuyForm(t, c);
    expect(find.text('دهب عادي'), findsOneWidget);
    expect(find.text('كسر'), findsOneWidget);
    expect(find.byKey(const ValueKey('lockBadge')), findsOneWidget);
    expect(find.byKey(const ValueKey('lockedToolNote')), findsNothing);
    await t.tap(find.text('كسر'));
    await _settle(t);
    expect(find.byKey(const ValueKey('lockedToolNote')), findsOneWidget);
    expect(find.text('الكسر مقفل لهذا المحل. هذا شكله فقط.'), findsOneWidget);
    // Its look shows (faded) but takes no taps or typing.
    expect(find.byKey(const ValueKey('lockedLook')), findsOneWidget);
    expect(find.descendant(of: find.byType(AbsorbPointer), matching: find.text('سعر غرام الكسر \$')), findsOneWidget);
    // The purchase calculation is untouched.
    expect(find.text('الإجمالي \$ (سعر الغرام × الوزن)'), findsNothing);
    expect(find.bySemanticsLabel('سعر غرام الذهب بالدولار'), findsOneWidget);
    expect(find.bySemanticsLabel('الوزن المشترى بالغرام'), findsOneWidget);
  });

  testWidgets('الكسر opened for the shop: no lock', (t) async {
    final c = _container(open: {'scrap'});
    addTearDown(c.dispose);
    await _openBuyForm(t, c);
    expect(find.text('كسر'), findsOneWidget);
    expect(find.byKey(const ValueKey('lockBadge')), findsNothing);
  });

  testWidgets('الورشة locked: its real look shows, faded, and nothing can be used', (t) async {
    final c = _container();
    addTearDown(c.dispose);
    await t.pumpWidget(_app(c, const WorkshopScreen()));
    await _settle(t);
    expect(find.text('الورشة مقفلة لهذا المحل. هذا شكلها فقط، والأرقام أمثلة.'), findsOneWidget);
    expect(find.byKey(const ValueKey('lockedLook')), findsOneWidget);
    expect(find.descendant(of: find.byType(AbsorbPointer), matching: find.text('+ حركة')), findsOneWidget);
    expect(find.descendant(of: find.byType(AbsorbPointer), matching: find.text('حركة ورشة')), findsOneWidget);
    await t.tap(find.text('+ حركة'), warnIfMissed: false);
    await t.pump();
    expect(find.text('الورشة مقفلة لهذا المحل'), findsOneWidget); // the toast
  });
}
