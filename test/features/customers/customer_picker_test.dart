import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

ProviderContainer _container([Role role = Role.owner]) {
  final c = ProviderContainer(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: role))),
    ],
  );
  c.listen(customersProvider, (_, _) {});
  c.listen(allPurchasesProvider, (_, _) {});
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

Future<List<Customer>> _customers(ProviderContainer c) async => c.read(customersProvider).value ?? const [];

/// Opens the picker, taps «+ زبون جديد», fills the add form and saves.
Future<void> _addFromPicker(WidgetTester t, String name, {String phone = ''}) async {
  await t.tap(find.byKey(const ValueKey('customerPicker')));
  await _settle(t);
  expect(find.text('+ زبون جديد'), findsOneWidget);
  await t.tap(find.byKey(const ValueKey('customerAddNew')));
  await _settle(t);
  expect(find.text('زبون جديد'), findsOneWidget);
  await t.enterText(find.byKey(const ValueKey('cuName')), name);
  if (phone.isNotEmpty) await t.enterText(find.byKey(const ValueKey('cuPhone')), phone);
  await t.tap(find.text('حفظ').last);
  await _settle(t);
}

String _pickerText(WidgetTester t) =>
    t.widget<Semantics>(find.descendant(of: find.byKey(const ValueKey('customerPicker')), matching: find.byType(Semantics)).first).properties.value!;

void main() {
  for (final size in const [Size(1200, 4000), Size(390, 3000)]) {
    final tag = size.width > 600 ? 'desktop' : 'phone';

    testWidgets('sale form ($tag): add new customer inline → selected, form kept', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = _container();
      addTearDown(c.dispose);
      await t.pumpWidget(_app(c, const SalesScreen()));
      await t.pump();
      c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
      await _settle(t);
      await t.enterText(find.byType(TextField).at(0), '110.5');
      await t.enterText(find.byType(TextField).at(1), '4.31');
      await _addFromPicker(t, 'زبون التجربة', phone: '0933000111');

      expect(_pickerText(t), 'زبون التجربة');
      expect(find.text('110.5'), findsOneWidget);
      expect(find.text('4.31'), findsOneWidget);
      expect(find.text('بيع جديد'), findsOneWidget);
      final all = await _customers(c);
      expect(all.where((x) => x.name == 'زبون التجربة' && x.phone == '0933000111'), hasLength(1));
    });
  }

  testWidgets('purchase form: typed name → «+ إضافة», saved purchase carries the customer', (t) async {
    t.view.physicalSize = const Size(1200, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = _container();
    addTearDown(c.dispose);
    await t.pumpWidget(_app(c, const SalesScreen()));
    await t.pump();
    c.read(mainSegmentProvider.notifier).set(MainSegment.buy);
    c.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
    await _settle(t);
    final weight = find.bySemanticsLabel('الوزن المشترى بالغرام');
    await t.enterText(find.descendant(of: weight, matching: find.byType(TextField)), '3.5');
    await t.tap(find.byKey(const ValueKey('customerPicker')));
    await _settle(t);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('customerSearch')), matching: find.byType(TextField)), 'سامي');
    await _settle(t);
    expect(find.text('+ إضافة "سامي"'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('customerAddNew')));
    await _settle(t);
    // Name carried over into the add form.
    expect(find.descendant(of: find.byKey(const ValueKey('cuName')), matching: find.text('سامي')), findsOneWidget);
    await t.tap(find.text('حفظ').last);
    await _settle(t);
    expect(_pickerText(t), 'سامي');
    expect(find.text('3.5'), findsOneWidget);

    final cu = (await _customers(c)).singleWhere((x) => x.name == 'سامي');
    await t.tap(find.text('حفظ').first);
    await _settle(t);
    final ps = c.read(allPurchasesProvider).value ?? const <Purchase>[];
    expect(ps.where((p) => p.weight == 3.5 && p.customerId == cu.id), hasLength(1));
  });

  testWidgets('exchange form: add new selects it; cancel keeps the previous selection', (t) async {
    t.view.physicalSize = const Size(390, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = _container();
    addTearDown(c.dispose);
    await t.pumpWidget(_app(c, const SalesScreen()));
    await t.pump();
    c.read(mainSegmentProvider.notifier).set(MainSegment.exchange);
    await _settle(t);
    expect(find.text('تبديل ذهب'), findsOneWidget);

    // Pick an existing customer first.
    await t.tap(find.byKey(const ValueKey('customerPicker')));
    await _settle(t);
    await t.tap(find.text('أبو خالد'));
    await _settle(t);
    expect(_pickerText(t), 'أبو خالد');

    // Open «+ زبون جديد» then cancel → still أبو خالد, nothing created.
    final before = (await _customers(c)).length;
    await t.tap(find.byKey(const ValueKey('customerPicker')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('customerAddNew')));
    await _settle(t);
    await t.enterText(find.byKey(const ValueKey('cuName')), 'ما بدي');
    await t.tap(find.text('إلغاء').last);
    await _settle(t);
    expect(_pickerText(t), 'أبو خالد');
    expect((await _customers(c)).length, before);

    // Validation is the same as الزبائن: empty name refused.
    await t.tap(find.byKey(const ValueKey('customerPicker')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('customerAddNew')));
    await _settle(t);
    await t.tap(find.text('حفظ').last);
    await _settle(t);
    expect(find.text('اكتب اسم الزبون'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('cuName')), 'أبو محمد');
    await t.tap(find.text('حفظ').last);
    await _settle(t);
    expect(_pickerText(t), 'أبو محمد');
    expect((await _customers(c)).where((x) => x.name == 'أبو محمد'), hasLength(1));

    // «— بدون —» clears it again (field stays optional).
    await t.tap(find.byKey(const ValueKey('customerPicker')));
    await _settle(t);
    await t.tap(find.text('— بدون —').last);
    await _settle(t);
    expect(_pickerText(t), '— بدون —');
  });

  testWidgets('roles that cannot add customers do not see «+ زبون جديد»', (t) async {
    t.view.physicalSize = const Size(390, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = _container(Role.viewer);
    addTearDown(c.dispose);
    String? picked = 'x';
    await t.pumpWidget(_app(c, CustomerPickerField(value: null, onChanged: (v) => picked = v)));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('customerPicker')));
    await _settle(t);
    expect(find.byKey(const ValueKey('customerAddNew')), findsNothing);
    expect(find.text('أبو خالد'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'جديد');
    await _settle(t);
    expect(find.textContaining('+ إضافة'), findsNothing);
    expect(picked, 'x');
  });

  test('matchCustomers: by name or phone digits', () {
    const a = Customer(id: 'a', name: 'أبو خالد', phone: '0933123456');
    const b = Customer(id: 'b', name: 'أم سامر', phone: '0944765432');
    expect(matchCustomers([a, b], ''), [a, b]);
    expect(matchCustomers([a, b], 'سامر'), [b]);
    expect(matchCustomers([a, b], '٠٩٣٣'), [a]);
  });
}
