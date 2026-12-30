/// Owner's notes of 2026-12-30 on مجوهرات الجود (Saudi base only): the gold
/// source pick in the lira, the workshop search, the smaller text and the
/// open tab tapped again.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/shell.dart' show scrollTabToTop;
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_text_scale.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/prices_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart';
import 'package:material_ui/material_ui.dart';

final _syrian = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل سوري', 'country': 'SY', 'base': 'saudi'});

void _home(ShopConfig shop) {
  HomeShop.saudi = shop.saudiBase;
  HomeShop.country = shop.country;
  Terms.saudi = HomeShop.saudiByDefault;
  AppMarket.current = Terms.saudi ? Market.saudi : Market.syria;
  addTearDown(() {
    HomeShop.saudi = Terms.saudi = false;
    HomeShop.country = '';
    AppMarket.current = Market.syria;
  });
}

const _gold = {21: KaratPrice(usdBuy: 100, usdSell: 105, sypBuy: 16350, sypSell: 16650), 22: KaratPrice(usdBuy: 104, usdSell: 108)};

void main() {
  group('gold source (Syrian shop on the Saudi base, in the lira)', () {
    test('the authority by default: the official lira grams stay', () async {
      _home(_syrian);
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.spToday, gold: _gold));
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw StateError('offline'));
      addTearDown(p.dispose);
      await pumpEventQueue();
      expect(b.settings.current.goldSource, GoldSourcePref.pma);
      expect(p.current.gold[21]!.sypSell, 16650);
    });

    test('الليرة اليوم picked: dollar × rate, the official grams dropped', () async {
      _home(_syrian);
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.spToday, gold: _gold));
      await b.settings.save(b.settings.current.withGoldSource(GoldSourcePref.spToday));
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw StateError('offline'));
      addTearDown(p.dispose);
      await pumpEventQueue();
      expect(p.current.gold[21]!.sypSell, isNull);
      expect(p.current.gold[21]!.usdSell, 105);
    });

    test('Dar Dahab: the pick changes nothing', () async {
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      b.snapshotsT.add(PriceSnapshot(id: 'g', takenAt: b.clock.now(), source: PriceSourceKind.spToday, gold: _gold));
      await b.settings.save(b.settings.current.withGoldSource(GoldSourcePref.spToday));
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => throw StateError('offline'));
      addTearDown(p.dispose);
      await pumpEventQueue();
      expect(p.current.gold[21]!.sypSell, 16650);
    });

    testWidgets('the page: both sources, the backup line follows the pick, no Telegram', (t) async {
      _home(_syrian);
      t.view.physicalSize = const Size(500, 3000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final prices = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw StateError('offline'));
      addTearDown(prices.dispose);
      await t.pumpWidget(ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(_syrian),
          dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
          pricesServiceProvider.overrideWithValue(prices),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
        ],
        child: MaterialApp(
          theme: buildTheme(_syrian.colors),
          builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: DisplayCurrencyScope(child: w!)),
          home: const Scaffold(body: PricesPage()),
        ),
      ));
      await t.pumpAndSettle();
      expect(find.text('احتياطي: الليرة اليوم'), findsOneWidget);
      await t.tap(find.descendant(of: find.byKey(const ValueKey('prGoldSource')), matching: find.text('الليرة اليوم')));
      await t.pumpAndSettle();
      expect(b.settings.current.goldSource, GoldSourcePref.spToday);
      expect(find.text('احتياطي: الهيئة العامة لإدارة المعادن الثمينة'), findsOneWidget);
      expect(find.text('الذهب: الليرة اليوم'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('prHowH')));
      await t.pumpAndSettle();
      expect(find.textContaining('تيليجرام'), findsNothing);
      expect(find.textContaining('الليرة الآن'), findsNothing);
      expect(find.textContaining('t.me'), findsNothing);
    });
  });

  group('workshop search', () {
    const w = Workshop(id: 'w1', name: 'ورشة النور', number: '17', phone: '0933');
    final moves = [const WorkshopMove(id: 'm', workshopId: 'w1', date: '2026-12-29', kind: MoveKind.goldOut, note: 'خاتم أبو سامر')];
    test('by name, number, move note; empty = all', () {
      expect(workshopMatches(w, moves, ''), isTrue);
      expect(workshopMatches(w, moves, workshopQuery(' النور ')), isTrue);
      expect(workshopMatches(w, moves, '17'), isTrue);
      expect(workshopMatches(w, moves, 'سامر'), isTrue);
      expect(workshopMatches(w, moves, 'الأمانة'), isFalse);
    });
    test('orders by title, customer, workshop, note', () {
      const o = ShopOrder(id: 'o', kind: OrderKind.repair, date: '2026-12-29', title: 'سلسال', note: 'لحام');
      expect(orderMatches(o, 'سلسال'), isTrue);
      expect(orderMatches(o, 'لحام'), isTrue);
      expect(orderMatches(o, 'أم خالد', customer: 'أم خالد'), isTrue);
      expect(orderMatches(o, 'النور', workshop: 'ورشة النور'), isTrue);
      expect(orderMatches(o, 'خاتم'), isFalse);
    });
  });

  group('text size', () {
    Future<double> size(WidgetTester t) async {
      await t.pumpWidget(const MaterialApp(home: AppTextScale(child: Text('نص', style: TextStyle(fontSize: 20)))));
      return MediaQuery.textScalerOf(t.element(find.text('نص'))).scale(20);
    }

    testWidgets('Saudi base: the shrink is taken back (own size)', (t) async {
      HomeShop.saudi = true;
      addTearDown(() => HomeShop.saudi = false);
      expect(saudiTextScale, 1.0);
      expect(await size(t), 20);
    });

    testWidgets('Dar Dahab: unchanged', (t) async {
      expect(await size(t), 20);
    });
  });

  testWidgets('the open tab tapped again: its list goes back to the top', (t) async {
    final nav = GlobalKey<NavigatorState>();
    final ctl = ScrollController();
    addTearDown(ctl.dispose);
    await t.pumpWidget(MaterialApp(
      home: Navigator(
        key: nav,
        onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => ListView(controller: ctl, children: [for (var i = 0; i < 80; i++) SizedBox(height: 50, child: Text('$i'))])),
      ),
    ));
    ctl.jumpTo(1500);
    await t.pump();
    scrollTabToTop(nav.currentContext);
    await t.pumpAndSettle();
    expect(ctl.offset, 0);
  });
}
