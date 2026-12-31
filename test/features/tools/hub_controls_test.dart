import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart';
import 'package:gold_shop_app/features/admin/license_gate.dart';
import 'package:gold_shop_app/features/sales/voice/voice_parse.dart';
import 'package:gold_shop_app/features/sales/widgets/karat_box.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';
import 'package:material_ui/material_ui.dart';

/// What the hub sets per shop (v204): its karats, and a message that ends.
final _shop = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});
final _now = DateTime.utc(2027, 1, 10, 9);
Map<String, Object?> _answer([List<int>? on]) => {'open': const <String>[], 'known': const <String>[], 'karats_enabled': ?on};
Sale _sale(String id, int karat) => Sale(id: id, date: '2027-01-10', karat: karat, price: 80, weight: 2, receivedUsd: 170);
final _refused = throwsA(isA<DataException>().having((e) => e.messageAr, 'message', karatLockedMessage));

Widget _app(FakeBackend b, Widget body) => ProviderScope(
  overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(b))],
  child: MaterialApp(
    theme: buildTheme(_shop.colors),
    builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
    home: Scaffold(body: body),
  ),
);

void main() {
  test('the gram of an added karat is the 24 one × karat ÷ 24; the five are as they were', () {
    const by = {
      24: KaratPrice(usdBuy: 96, usdSell: 120, sypBuy: 960, sypSell: 1200),
      21: KaratPrice(usdBuy: 80, usdSell: 100),
    };
    const p = PricesState(gold: by, fx: FxRate(buy: 10, sell: 10));
    expect((p.usdPerGram(9, Side.sell), p.usdPerGram(9, Side.buy), p.sypPerGram(9, Side.sell)), (45, 36, 450));
    expect((p.usdPerGram(21, Side.sell), p.sypPerGram(21, Side.sell)), (100, 1000));
    expect(p.usdPerGram(18, Side.sell), isNull, reason: 'a missing price of the five is still missing');
    expect(const PricesState().usdPerGram(9, Side.sell), isNull);
    expect(karatsWith([21, 9, 12, 9]), [24, 22, 21, 18, 14, 12, 9]);
    expect(karatsWith(const []), karats);
  });

  test('the answer is kept for offline; an older server says nothing', () async {
    final store = MemoryStore();
    await FeatureStore(store).apply(_answer([21, 9]), now: _now);
    final again = FeatureStore(store);
    await again.load();
    expect(again.karatsEnabled, {21, 9});
    await again.apply(_answer(), now: _now);
    expect(again.karatsEnabled, isNull);
    await again.apply(_answer([]), now: _now);
    expect(again.karatsEnabled, isNull, reason: 'an empty list never locks everything');
  });

  test('a new sale needs an enabled karat; the old ones stay, buying is free', () async {
    final b = FakeBackend(signedInAs: Role.owner, seed: false);
    await b.sales.add(_sale('old', 22));
    await b.features.apply(_answer([21, 9]), now: _now);
    await b.sales.add(_sale('s1', 9));
    await expectLater(b.sales.add(_sale('s2', 22)), _refused);
    await expectLater(b.sales.addAll([_sale('s3', 21), _sale('s4', 18)]), _refused);
    await b.sales.update(_sale('old', 22).copyWith(price: 90));
    await expectLater(b.sales.update(_sale('s1', 22)), _refused);
    await b.purchases.add(const Purchase(id: 'p1', date: '2027-01-10', karat: 14, price: 50, weight: 3, total: 150));
    expect(b.salesT.keys, ['old', 's1']);
    expect(stockLines(opening: const {}, purchases: const [], sales: b.salesT.values).map((l) => (l.karat, l.sold)), [(24, 0), (22, 2), (21, 0), (18, 0), (14, 0), (9, 2)]);
  });

  test('a form starts on an enabled karat; the voice knows the added ones', () {
    expect([startKarat(null, 22), startKarat({22, 21}, 22), startKarat({18, 9}, 22), startKarat({9}, 21)], [22, 22, 18, 9]);
    expect(karatChoices({21, 9, 23}), [9, 14, 18, 21, 22, 23, 24]);
    expect(parseVoiceSale('خاتم عيار 9 وزنه 3', more: {9}).karat, 9);
    expect(parseVoiceSale('خاتم عيار 9 وزنه 3').karat, isNot(9));
  });

  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('locked karats show a lock and are not chosen, ${size.width.toInt()} wide', (t) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final b = FakeBackend(signedInAs: Role.owner, seed: false);
      await t.runAsync(() => b.features.apply(_answer([21, 9]), now: _now));
      final picked = <int>[];
      await t.pumpWidget(_app(b, Center(child: KaratBox(value: 21, onChanged: picked.add))));
      await t.pump();
      Future<void> choose(String k) async {
        await t.tap(find.byType(KaratBox));
        await t.pumpAndSettle();
        await t.tap(find.text(k).last);
        await t.pump(const Duration(milliseconds: 400));
      }

      await t.tap(find.byType(KaratBox));
      await t.pumpAndSettle();
      expect([for (final k in [9, 14, 18, 21, 22, 24]) if (find.byKey(ValueKey('locked_$k')).evaluate().isNotEmpty) k], [14, 18, 22, 24]);
      await t.tap(find.text('24'));
      await t.pump(const Duration(milliseconds: 400));
      expect(picked, isEmpty);
      expect(find.text(karatLockedMessage), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      await choose('9');
      expect(picked, [9]);
      // An older server: the five, none locked.
      await t.runAsync(() => b.features.apply(_answer(), now: _now));
      await t.pumpAndSettle();
      await choose('24');
      expect(picked, [9, 24]);
      await t.pumpAndSettle();
    });
  }

  testWidgets('the developer\'s message leaves the screen at its end, with no connection', (t) async {
    final b = FakeBackend(signedInAs: Role.owner);
    var now = _now;
    final info = LicenseInfo.fromJson({'owner_message': 'رسالة ساعة', 'owner_message_until': _now.add(const Duration(hours: 1)).toIso8601String()});
    expect(LicenseInfo.fromJson(info.toJson()), info);
    b.license.set(LicenseState(info: info, checkedAt: _now));
    await t.pumpWidget(ProviderScope(
      overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(b)), clockProvider.overrideWithValue(_Clock(() => now))],
      child: MaterialApp(theme: buildTheme(_shop.colors), home: const LicenseGate(child: SizedBox())),
    ));
    await t.pump();
    await t.pump();
    expect(find.text('رسالة ساعة'), findsOneWidget);
    now = _now.add(const Duration(hours: 1, seconds: 1));
    await t.pump(const Duration(hours: 1, seconds: 1));
    expect(find.text('رسالة ساعة'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}

class _Clock implements AppClock {
  const _Clock(this.read);
  final DateTime Function() read;
  @override
  DateTime now() => read();
}
