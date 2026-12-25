import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';

/// The packages' locks and limits (v172).
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});
final _now = DateTime.utc(2027, 1, 10, 9);
const _keys = {
  Features.cashbox, Features.expenses, Features.customers, Features.reports, Features.zakat, Features.whatsapp, Features.zatca, //
};

/// The server's answer with every key open except [closed].
Map<String, Object?> _answer({Set<String> closed = const {}, Map<String, Object?>? limits, List<int>? karats}) => {
  'open': [Features.workshop, Features.displayPieces, Features.settingsTools, Features.autoPrices, for (final k in _keys) if (!closed.contains(k)) k],
  'known': [Features.workshop, Features.displayPieces, Features.settingsTools, Features.autoPrices, ..._keys],
  'limits': ?limits,
  'karats': ?karats,
};

Matcher _refused(String code) => throwsA(isA<DataException>().having((e) => e.code, 'code', code));
Sale _sale(String id, int karat) => Sale(id: id, date: '2027-01-10', karat: karat, price: 80, weight: 2, receivedUsd: 170);

Widget _app(FakeBackend b, Widget body) => ProviderScope(
  overrides: [
    shopConfigProvider.overrideWithValue(_shop),
    dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
    lockStoreProvider.overrideWithValue(InMemoryLockStore()),
  ],
  child: MaterialApp(
    theme: buildTheme(_shop.colors),
    builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
    home: Scaffold(body: body),
  ),
);

void main() {
  group('which keys are open', () {
    test('a server that does not know them: open, and the two old ones follow settings_tools', () async {
      final f = FeatureStore.memory();
      expect(_keys.every(f.isOpen), isTrue);
      await f.apply({'open': <String>[], 'known': ['settings_tools']}, now: _now);
      expect({for (final k in _keys) if (!f.isOpen(k)) k}, {Features.cashbox, Features.expenses});
    });

    test('known and closed: closed; karats survive a restart', () async {
      final store = MemoryStore();
      final f = FeatureStore(store);
      await f.apply(_answer(closed: _keys, limits: {'shop_limits': {'karats': 2}}, karats: [18, 21]), now: _now);
      expect(_keys.any(f.isOpen), isFalse);
      final again = FeatureStore(store);
      await again.load();
      expect(again.karatsInUse, {18, 21});
      expect(again.limit(Features.shopLimits, 'karats'), 2);
      expect(jsonDecode((await store.read('features'))!), containsPair('karats', [18, 21]));
    });
  });

  test('closed: nothing new is written, what was saved stays', () async {
    final b = FakeBackend(signedInAs: Role.owner);
    final customers = b.customersT.length, expenses = b.expensesT.length;
    await b.features.apply(_answer(closed: _keys), now: _now);
    await expectLater(b.customers.add(const Customer(id: 'c9', name: 'سالم')), _refused('tool_locked'));
    await expectLater(b.customers.delete(b.customersT.keys.first), _refused('tool_locked'));
    await expectLater(b.expenses.add(const Expense(id: 'e9', date: '2027-01-10', category: 'إيجار', amountUsd: 5)), _refused('tool_locked'));
    await expectLater(b.cashCloses.add(const CashClose(id: 'x9', date: '2027-01-10', expected: {}, counted: {})), _refused('tool_locked'));
    expect((b.customersT.length, b.expensesT.length), (customers, expenses));
    await b.features.apply(_answer(), now: _now);
    await b.customers.add(const Customer(id: 'c9', name: 'سالم'));
    expect(b.customersT.length, customers + 1);
  });

  group('limits', () {
    test('karats: one in use always passes, a new one over the limit does not', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      await b.sales.add(_sale('s1', 18));
      await b.features.apply(_answer(limits: {'shop_limits': {'karats': 2}}), now: _now);
      await b.sales.add(_sale('s2', 21));
      await b.sales.add(_sale('s3', 18));
      await expectLater(b.sales.add(_sale('s4', 24)), _refused('feature_limit'));
      await expectLater(b.sales.update(_sale('s1', 24)), _refused('feature_limit'));
      // A basket goes in whole or not at all.
      await expectLater(b.sales.addAll([_sale('s5', 21), _sale('s6', 22)]), _refused('feature_limit'));
      expect(b.salesT.keys, ['s1', 's2', 's3']);
    });

    test('a basket cannot bring two new karats past the limit; other devices count', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      await b.features.apply(_answer(limits: {'shop_limits': {'karats': 2}}, karats: [18]), now: _now);
      await expectLater(b.sales.addAll([_sale('s1', 21), _sale('s2', 22)]), _refused('feature_limit'));
      await b.sales.addAll([_sale('s1', 18), _sale('s2', 21)]);
      expect(b.salesT.length, 2);
    });

    test('old gold of any karat is still bought', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      await b.features.apply(_answer(limits: {'shop_limits': {'karats': 1}}, karats: [21]), now: _now);
      await b.purchases.add(const Purchase(id: 'p1', date: '2027-01-10', karat: 14, price: 50, weight: 3, total: 150));
      expect(b.purchasesT.length, 1);
    });

    test('workshops: a new one is refused at the limit, an old one can be edited', () async {
      final b = FakeBackend(signedInAs: Role.owner);
      await b.features.apply(_answer(), now: _now);
      await b.workshops.saveWorkshop(const Workshop(id: 'w0', name: 'ورشة أولى'));
      final n = b.workshopsT.length;
      await b.features.apply(_answer(limits: {'workshop': {'workshops': n}}), now: _now);
      await expectLater(b.workshops.saveWorkshop(const Workshop(id: 'w9', name: 'ورشة')), _refused('feature_limit'));
      await b.workshops.saveWorkshop(b.workshopsT.values.first);
      expect(b.workshopsT.length, n);
    });
  });

  testWidgets('settings: closed rows carry the lock, the others do not', (t) async {
    await t.binding.setSurfaceSize(const Size(500, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final b = FakeBackend(signedInAs: Role.owner);
    await b.features.apply(_answer(closed: {Features.cashbox, Features.zakat}), now: _now);
    await t.pumpWidget(_app(b, const SettingsScreen()));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('lockBadge')), findsNWidgets(2));
    expect(find.descendant(of: find.byKey(const ValueKey('row_إغلاق الصندوق اليومي')), matching: find.byKey(const ValueKey('lockBadge'))), findsOneWidget);
  });

  testWidgets('a locked tab shows its title and the note, and opens by itself', (t) async {
    final b = FakeBackend(signedInAs: Role.owner);
    await b.features.apply(_answer(closed: {Features.reports}), now: _now);
    await t.pumpWidget(_app(b, LockedTab(tool: Features.reports, title: 'التقارير', message: 'مقفلة', builder: (_) => const Text('open'))));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('lockedToolNote')), findsOneWidget);
    expect(find.text('open'), findsNothing);
    await b.features.apply(_answer(), now: _now);
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('open'), findsOneWidget);
  });
}
