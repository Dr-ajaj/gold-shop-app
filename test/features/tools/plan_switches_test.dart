import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/sales/widgets/prices_card.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';

/// Plan switches (v148): `auto_prices` and `settings_tools` are open unless
/// the server knows them and keeps them closed; `staff.limit` caps employees.
final _shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
final _now = DateTime.utc(2026, 12, 16, 9);

const _allKeys = ['scrap', 'workshop', 'custom_orders', 'repairs', 'price_alerts', 'auto_prices', 'settings_tools'];

/// The basic plan's answer: the two plan keys closed, one employee allowed.
Map<String, Object?> _basic({int used = 1}) => {
  'shop_id': 's1',
  'open': <String>[],
  'known': _allKeys,
  'staff': {'limit': 1, 'used': used},
  'server_time': '2026-12-16T09:00:00Z',
};

FakeBackend _basicShop() {
  final b = FakeBackend(signedInAs: Role.owner);
  b.membersT.remove('m2'); // one employee (سامر) besides the owner
  return b;
}

Future<void> _pump(WidgetTester t, FakeBackend b, Widget screen) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(_shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ],
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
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
  group('FeatureStore rule', () {
    test('no answer yet: the two plan keys are open, the new tools closed', () {
      final f = FeatureStore.memory();
      expect(f.isOpen(Features.autoPrices), isTrue);
      expect(f.isOpen(Features.settingsTools), isTrue);
      expect(f.isOpen(Features.scrap), isFalse);
      expect(f.effective, Features.defaultOpen);
      expect(f.staffLimit, isNull);
    });

    test('known and not open → closed; known and open → open', () async {
      final f = FeatureStore.memory();
      await f.apply(_basic(), now: _now);
      expect(f.isOpen(Features.autoPrices), isFalse);
      expect(f.isOpen(Features.settingsTools), isFalse);
      // The rest are not in this server's list yet; expenses and the drawer follow settings_tools.
      expect(f.effective, {Features.entryGuard, Features.photoWebp, Features.customers, Features.reports, Features.zakat, Features.whatsapp, Features.zatca, Features.landscape, Features.language, Features.voiceSale, Features.priceToday, Features.weightSearch});
      expect(f.staffLimit, 1);
      expect(f.staffUsed, 1);
      await f.apply({..._basic(), 'open': ['auto_prices', 'scrap']}, now: _now);
      expect(f.isOpen(Features.autoPrices), isTrue);
      expect(f.isOpen(Features.settingsTools), isFalse);
      expect(f.isOpen(Features.scrap), isTrue);
    });

    test('known missing (older server) or lacking the key → open', () async {
      final f = FeatureStore.memory();
      await f.apply({'open': <String>[]}, now: _now);
      expect(f.isOpen(Features.autoPrices), isTrue);
      expect(f.isOpen(Features.settingsTools), isTrue);
      expect(f.staffLimit, isNull);
      await f.apply({'open': <String>[], 'known': ['scrap', 'workshop']}, now: _now);
      expect(f.isOpen(Features.autoPrices), isTrue);
      expect(f.isOpen(Features.settingsTools), isTrue);
      expect(f.isOpen(Features.scrap), isFalse);
    });

    test('no limit: staff.limit null', () async {
      final f = FeatureStore.memory();
      await f.apply({'open': <String>[], 'known': _allKeys, 'staff': {'limit': null, 'used': 3}}, now: _now);
      expect(f.staffLimit, isNull);
      expect(f.staffUsed, 3);
      expect(const StaffQuota(used: 3).full, isFalse);
      expect(const StaffQuota(limit: 1, used: 1).full, isTrue);
      expect(const StaffQuota(limit: 2, used: 1).full, isFalse);
    });

    test('old stored JSON (only open) still loads; new answer persists known + staff', () async {
      final store = MemoryStore();
      await store.write('features', jsonEncode({'open': ['scrap'], 'fetched_at': '2026-12-01T10:00:00.000Z'}));
      final old = FeatureStore(store);
      await old.load();
      expect(old.isOpen(Features.scrap), isTrue);
      expect(old.isOpen(Features.autoPrices), isTrue);
      expect(old.known, isNull);
      expect(old.fetchedAt, isNotNull);

      await old.apply(_basic(), now: _now);
      final again = FeatureStore(store);
      await again.load();
      expect(again.isOpen(Features.autoPrices), isFalse);
      expect(again.isOpen(Features.settingsTools), isFalse);
      expect(again.staffLimit, 1);
      expect(again.staffUsed, 1);
    });

    test('featureOpenProvider: plan keys open while loading and until the server closes them', () async {
      final b = FakeBackend(signedInAs: Role.owner);
      final c = ProviderContainer(overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(b))]);
      addTearDown(c.dispose);
      // Loading: plan keys open, a new tool closed.
      expect(c.read(featureOpenProvider(Features.autoPrices)), isTrue);
      expect(c.read(featureOpenProvider(Features.scrap)), isFalse);
      c.listen(openFeaturesProvider, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(c.read(featureOpenProvider(Features.settingsTools)), isTrue);
      await b.features.apply(_basic(), now: _now);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(featureOpenProvider(Features.settingsTools)), isFalse);
      expect(c.read(featureOpenProvider(Features.autoPrices)), isFalse);
    });

    test('server error staff_limit_reached reads as the Arabic message', () {
      expect(isStaffLimitMessage('staff_limit_reached'), isTrue);
      expect(isStaffLimitMessage('something else'), isFalse);
      expect(staffLimitError(1).messageAr, 'وصلت لحد الموظفين بخطتك (1). لزيادة العدد كلّم المطوّر.');
    });
  });

  group('auto_prices closed', () {
    test('LivePricesService.refresh fetches nothing', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      var calls = 0;
      var allowed = false;
      final p = LivePricesService(
        settings: b.settings,
        snapshots: b.priceSnapshots,
        clock: b.clock,
        fetch: (u) async {
          calls++;
          throw const SocketException('no net');
        },
        server: () async {
          calls++;
          return null;
        },
        autoAllowed: () => allowed,
      );
      await p.refresh();
      expect(calls, 0);
      expect(p.current.goldStatus, isNot(SourceStatus.loading));
      expect(b.snapshotsT, isEmpty);
      allowed = true;
      await p.refresh();
      expect(calls, greaterThan(0));
    });

    test('demo prices: refresh is a no-op too, manual entry still works', () async {
      final b = FakeBackend(signedInAs: Role.owner);
      await b.features.apply(_basic(), now: _now);
      final before = b.prices.current;
      b.prices.nextGoldStatus = SourceStatus.offline;
      await b.prices.refresh();
      expect(b.prices.current.goldStatus, before.goldStatus);
      await b.prices.setManual(fx: const FxRate(buy: 14000, sell: 14100));
      expect(b.prices.current.fx!.sell, 14100);
      expect(b.prices.current.manualFx, isTrue);
    });

    testWidgets('prices page: one line + manual entry; no source, auto switch or refresh', (t) async {
      final b = _basicShop();
      await b.features.apply(_basic(), now: _now);
      await _pump(t, b, const PricesPage());
      expect(find.text(manualOnlyLine), findsOneWidget);
      expect(find.byKey(const ValueKey('prManualEdit')), findsOneWidget);
      expect(find.byKey(const ValueKey('prSource')), findsNothing);
      expect(find.byKey(const ValueKey('prAuto')), findsNothing);
      expect(find.text('تحديث الآن'), findsNothing);
      await t.tap(find.byKey(const ValueKey('prManualEdit')));
      await t.pumpAndSettle();
      expect(find.text('تعديل الأسعار يدوياً'), findsOneWidget);
    });

    testWidgets('prices page with the plan key open: as before', (t) async {
      await _pump(t, FakeBackend(signedInAs: Role.owner), const PricesPage());
      expect(find.text(manualOnlyLine), findsNothing);
      expect(find.byKey(const ValueKey('prSource')), findsOneWidget);
      expect(find.byKey(const ValueKey('prAuto')), findsOneWidget);
      expect(find.text('تحديث الآن'), findsOneWidget);
    });

    testWidgets('sales prices card: no refresh button, manual edit stays', (t) async {
      final b = _basicShop();
      await b.features.apply(_basic(), now: _now);
      await _pump(t, b, const SingleChildScrollView(child: PricesCard()));
      expect(find.bySemanticsLabel('تحديث الأسعار'), findsNothing);
      expect(find.bySemanticsLabel('تعديل يدوي'), findsOneWidget);
    });

    testWidgets('sales prices card with the plan key open: refresh stays', (t) async {
      await _pump(t, FakeBackend(signedInAs: Role.owner), const SingleChildScrollView(child: PricesCard()));
      expect(find.bySemanticsLabel('تحديث الأسعار'), findsOneWidget);
      expect(find.bySemanticsLabel('تعديل يدوي'), findsOneWidget);
    });
  });

  group('settings_tools closed', () {
    testWidgets('the four rows carry a lock; a tap says so and opens nothing', (t) async {
      final b = _basicShop();
      await b.features.apply(_basic(), now: _now);
      await _pump(t, b, const SettingsScreen());
      await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
      await t.tap(find.byKey(const ValueKey('groupHeader_team')));
      await t.pumpAndSettle();
      for (final r in ['المخزون', 'المصاريف', 'إغلاق الصندوق اليومي', 'سجل النشاط']) {
        expect(find.descendant(of: find.byKey(ValueKey('row_$r')), matching: find.byKey(const ValueKey('lockBadge'))), findsOneWidget, reason: r);
      }
      for (final r in ['الأمان', 'الموظفون']) {
        expect(find.descendant(of: find.byKey(ValueKey('row_$r')), matching: find.byKey(const ValueKey('lockBadge'))), findsNothing, reason: r);
      }
      await t.tap(find.byKey(const ValueKey('row_المخزون')));
      await t.pump();
      expect(find.text(settingsToolLockedMessage), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.byType(StockPage), findsNothing);
    });

    testWidgets('open: no locks, the row opens its page', (t) async {
      await _pump(t, FakeBackend(signedInAs: Role.owner), const SettingsScreen());
      await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('lockBadge')), findsNothing);
      await t.tap(find.byKey(const ValueKey('row_المخزون')));
      await t.pumpAndSettle();
      expect(find.byType(StockPage), findsOneWidget);
    });
  });

  group('employee limit', () {
    testWidgets('at the limit: the count line shows and the invite is refused', (t) async {
      final b = _basicShop();
      await b.features.apply(_basic(), now: _now);
      await _pump(t, b, const EmployeesPage());
      expect(find.text('الموظفين: 1 من 1'), findsOneWidget);
      final before = b.membersT.length;
      await t.enterText(find.byKey(const ValueKey('emEmail')), 'new@dardahab.com');
      await t.tap(find.text('إرسال دعوة'));
      await t.pump();
      expect(find.text('وصلت لحد الموظفين بخطتك (1). لزيادة العدد كلّم المطوّر.'), findsOneWidget);
      expect(b.membersT.length, before);
      // The QR invite is refused too.
      await t.tap(find.text('دعوة موظف (QR)'));
      await t.pump();
      expect(find.byKey(const ValueKey('inviteQr')), findsNothing);
    });

    testWidgets('under the limit: the invite goes through', (t) async {
      final b = _basicShop()..membersT.remove('m1');
      await b.features.apply(_basic(used: 0), now: _now);
      await _pump(t, b, const EmployeesPage());
      expect(find.text('الموظفين: 0 من 1'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('emEmail')), 'new@dardahab.com');
      await t.tap(find.text('إرسال دعوة'));
      await t.pump();
      expect(b.membersT.values.any((m) => m.email == 'new@dardahab.com'), isTrue);
    });

    testWidgets('no limit: no count line', (t) async {
      await _pump(t, FakeBackend(signedInAs: Role.owner), const EmployeesPage());
      expect(find.byKey(const ValueKey('staffQuota')), findsNothing);
    });
  });
}
