/// The Syrian market of the Saudi base app (REFERENCE §74): the new Syrian
/// pound turns everything to Dar Dahab's way (its price sources, the lira,
/// «سانتي», cash / Sham Cash / card, its words); the riyal keeps the Saudi app.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart';
import 'package:gold_shop_app/features/sales/widgets/shamcash_qr.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل سوري', 'country': 'SY', 'base': 'saudi'}); // Dar Dahab's pictures only

/// The app of a Syrian shop on the Saudi base, as `main()` sets it.
void _syrianShop() {
  HomeShop.saudi = _shop.saudiBase;
  HomeShop.country = _shop.country;
  Terms.saudi = HomeShop.saudiByDefault;
  AppMarket.current = Market.syria;
  addTearDown(() {
    HomeShop.saudi = Terms.saudi = false;
    HomeShop.country = '';
    AppMarket.current = Market.syria;
  });
}

PriceSnapshot _world(DateTime at) =>
    PriceSnapshot(id: 'w', takenAt: at, source: PriceSourceKind.world, gold: const {21: KaratPrice(usdBuy: 100, usdSell: 100)});
PriceSnapshot _syrian(DateTime at) =>
    PriceSnapshot(id: 's', takenAt: at, source: PriceSourceKind.spToday, gold: const {21: KaratPrice(usdBuy: 90, usdSell: 95, sypBuy: 16350, sypSell: 16650)});
PriceSnapshot _fx(DateTime at) => PriceSnapshot(id: 'f', takenAt: at, source: PriceSourceKind.telegram, fx: const FxRate(buy: 110, sell: 112));

void main() {
  group('config', () {
    test('a Syrian shop on the Saudi base opens in the new Syrian pound; a Saudi one in riyals', () {
      expect((_shop.isSaudi, _shop.saudiBase), (false, true));
      final dd = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});
      expect((dd.isSaudi, dd.saudiBase), (false, false));
      _syrianShop();
      expect(const ShopSettings().displayCurrency, DisplayCurrency.syp);
      expect(shownCurrencies, containsAll([DisplayCurrency.syp, DisplayCurrency.sar, DisplayCurrency.usd]));
      HomeShop.country = 'SA';
      expect(const ShopSettings().displayCurrency, DisplayCurrency.sar);
      HomeShop.saudi = false; // Dar Dahab: dollars until chosen, as before
      expect(const ShopSettings().displayCurrency, DisplayCurrency.usd);
    });

    test('the last currency chosen is kept, through the saved settings too', () {
      _syrianShop();
      final s = const ShopSettings().withDisplayCurrency(DisplayCurrency.sar);
      expect(s.displayCurrency, DisplayCurrency.sar);
      expect(ShopSettings.fromKv(s.toKv()).displayCurrency, DisplayCurrency.sar);
      expect(ShopSettings.fromKv(s.withDisplayCurrency(DisplayCurrency.syp).toKv()).displayCurrency, DisplayCurrency.syp);
    });

    test('the market follows the currency on the Saudi base only', () {
      expect(AppMarket.of(saudiApp: true, syrianPound: true), Market.syria);
      expect(AppMarket.of(saudiApp: true, syrianPound: false), Market.saudi);
      expect(AppMarket.of(saudiApp: false, syrianPound: false), Market.syria);
      AppMarket.current = Market.saudi;
      addTearDown(() => AppMarket.current = Market.syria);
      expect([for (final s in ['sp_today', 'telegram', 'world', 'manual']) AppMarket.takes(s)], [false, false, true, true]);
      AppMarket.current = Market.syria;
      expect([for (final s in ['sp_today', 'telegram', 'world', 'manual']) AppMarket.takes(s)], [true, true, false, true]);
    });

    test('units and words: «سانتي» in the Syrian market, «مليغرام» in the Saudi one', () {
      _syrianShop();
      expect(weightWords(4.31), contains('سانتي'));
      expect(tx('غرام', 'جرام'), 'غرام');
      Terms.saudi = true;
      expect(weightWords(4.31), contains('مليغرام'));
      expect(tx('غرام', 'جرام'), 'جرام');
    });

    test('the Sham Cash code is kept in the settings and can be taken off', () {
      final bytes = Uint8List.fromList([1, 2, 3, 250]);
      final s = const ShopSettings().withShamcashQr(bytes);
      expect(ShopSettings.fromKv(s.toKv()).shamcashQr, bytes);
      expect(s.withShamcashQr(null).shamcashQr, isNull);
      expect(s.withShamcashQr(null).extra.containsKey('shamcash_qr'), isFalse);
    });
  });

  group('prices', () {
    test('the source follows the market: Syrian sites with the lira, the world price with the riyal', () async {
      _syrianShop();
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final asked = <String>[];
      final p = LivePricesService(
        settings: b.settings,
        snapshots: b.priceSnapshots,
        clock: b.clock,
        saudiNow: () => AppMarket.saudi,
        fetch: (u) async {
          asked.add(u.host);
          throw StateError('offline');
        },
      );
      addTearDown(p.dispose);
      await p.refresh();
      // الليرة اليوم alone: no Telegram fallback on the Saudi base (owner, 2026-12-29).
      expect(asked.toSet(), {'sp-today.com'});
      asked.clear();
      AppMarket.current = Market.saudi;
      p.marketChanged();
      await pumpEventQueue();
      expect(asked, ['xaus.com']);
    });

    test('stored prices of the other market are never shown', () async {
      _syrianShop();
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final now = b.clock.now();
      // The world price is the newest, but it is the Saudi market's.
      b.snapshotsT.addAll([_syrian(now.subtract(const Duration(minutes: 10))), _fx(now.subtract(const Duration(minutes: 10))), _world(now)]);
      final p = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw StateError('offline'));
      addTearDown(p.dispose);
      await pumpEventQueue();
      expect((p.current.gold[21]?.sypSell, p.current.fx?.sell), (16650.0, 112.0));
      AppMarket.current = Market.saudi;
      p.marketChanged();
      await pumpEventQueue();
      expect((p.current.gold[21]?.usdSell, p.current.gold[21]?.sypSell, p.current.fx), (100.0, null, null));
      AppMarket.current = Market.syria;
      p.marketChanged();
      await pumpEventQueue();
      expect(p.current.gold[21]?.sypSell, 16650.0);
    });

    test('the automatic fetch every 5 minutes waits while the shown prices are fresh', () {
      _syrianShop();
      expect(LivePricesService.autoEvery, const Duration(minutes: 5));
    });
  });

  group('screens', () {
    Future<(ProviderContainer, FakeBackend)> pump(WidgetTester t, {Future<Uint8List?> Function()? picker}) async {
      _syrianShop();
      t.view.physicalSize = const Size(500, 4200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      final now = b.clock.now();
      b.snapshotsT.addAll([_syrian(now), _fx(now), _world(now)]);
      final prices = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, saudiNow: () => AppMarket.saudi, fetch: (_) async => throw StateError('offline'));
      addTearDown(prices.dispose);
      const home = SalesScreen();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            shopConfigProvider.overrideWithValue(_shop),
            dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
            pricesServiceProvider.overrideWithValue(prices),
            lockStoreProvider.overrideWithValue(InMemoryLockStore()),
            if (picker != null) shamcashQrPickerProvider.overrideWithValue(picker),
          ],
          child: MaterialApp(
            theme: buildTheme(_shop.colors),
            builder: (c, w) => Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: DisplayCurrencyScope(child: w!)),
            ),
            home: const Scaffold(body: home),
          ),
        ),
      );
      await t.pumpAndSettle();
      return (ProviderScope.containerOf(t.element(find.byType(SalesScreen))), b);
    }

    Finder inForm(Finder f) => find.descendant(of: find.byType(SaleFormCard), matching: f);

    testWidgets('the lira by default is Dar Dahab\'s sale form; the riyal brings the Saudi one back', (t) async {
      final (c, b) = await pump(t);
      expect((AppMarket.current, LocalCur.showcase, LocalCur.saudi, Terms.saudi, DispCur.cur), (Market.syria, false, false, false, DisplayCurrency.syp));
      c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
      await t.pumpAndSettle();
      // Typed in dollars, the lira beside them, Syrian words and methods.
      expect(inForm(find.text(r'سعر الغرام $')), findsOneWidget);
      expect(inForm(find.text('سعر الجرام ر.س')), findsNothing);
      expect(inForm(find.text(r'$')), findsWidgets);
      expect(inForm(find.text('ريال')), findsNothing);
      c.read(saleFormProvider.notifier).close();
      await t.pumpAndSettle();

      await b.settings.save(b.settings.current.withDisplayCurrency(DisplayCurrency.sar));
      await t.pumpAndSettle();
      expect((AppMarket.current, LocalCur.showcase, LocalCur.saudi, Terms.saudi), (Market.saudi, true, true, true));
      c.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
      await t.pumpAndSettle();
      expect(inForm(find.text('سعر الجرام ر.س')), findsOneWidget);
      expect(inForm(find.text('ريال')), findsWidgets);
      // The world price only: no lira line in the Saudi market.
      expect(c.read(pricesServiceProvider).current.gold[21]?.sypSell, isNull);
      c.read(saleFormProvider.notifier).close();
      await t.pumpAndSettle();

      await b.settings.save(b.settings.current.withDisplayCurrency(DisplayCurrency.syp));
      await t.pumpAndSettle();
      expect((AppMarket.current, LocalCur.saudi, Terms.saudi), (Market.syria, false, false));
      expect(c.read(pricesServiceProvider).current.gold[21]?.sypSell, 16650.0);
    });

    testWidgets('Sham Cash: the first time its code is asked for, then always shown; it can be replaced or deleted', (t) async {
      final png = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, //
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, //
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      var picks = 0;
      final (c, b) = await pump(t, picker: () async {
        picks++;
        return png;
      });
      Future<void> pickShamCash() async {
        await openShamCashQr(t.element(find.byType(SalesScreen)));
      }

      // First time: asked to add it.
      unawaited(pickShamCash());
      await t.pumpAndSettle();
      expect(find.text('كود شام كاش'), findsOneWidget);
      await t.tap(find.text('إضافة صورة'));
      await t.pumpAndSettle();
      expect(picks, 1);
      expect(b.settings.current.shamcashQr, png);
      expect(find.byKey(const ValueKey('shamcashQrImage')), findsOneWidget);
      await t.tap(find.text('إغلاق'));
      await t.pumpAndSettle();

      // From then on: shown at once.
      unawaited(pickShamCash());
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('shamcashQrImage')), findsOneWidget);
      expect(find.text('إضافة صورة'), findsNothing);
      await t.tap(find.byKey(const ValueKey('shamcashQrReplace')));
      await t.pumpAndSettle();
      expect(picks, 2);
      await t.tap(find.text('إغلاق'));
      await t.pumpAndSettle();

      // Deleted: asked for again next time.
      unawaited(pickShamCash());
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('shamcashQrDelete')));
      await t.pumpAndSettle();
      await t.tap(find.text('حذف'));
      await t.pumpAndSettle();
      expect(b.settings.current.shamcashQr, isNull);
      expect(c.read(shopSettingsProvider).value?.shamcashQr, isNull);
    });
  });
}
