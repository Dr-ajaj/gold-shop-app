/// Owner's notes of 2026-12-30 (second round) on مجوهرات الجود, Saudi base
/// only: «ل.س» on the left in the month summary, the date pill kept on
/// «شراء» / «تبديل», and the account picture.
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/account_avatar.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart';
import 'package:gold_shop_app/data/avatar/avatar_shrink.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/prices/live_prices_service.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/sales/widgets/period_chips.dart' show MonthSummary;
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show SegControl;
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final _syrian = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'محل سوري', 'country': 'SY', 'base': 'saudi'});
final _darDahab = ShopConfig.fromJson('dar_dahab', const {'name_ar': 'دار دهب'});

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

Future<FakeBackend> _pump(WidgetTester t, ShopConfig shop, Widget home, {bool animate = false, List<Override> more = const []}) async {
  _home(shop);
  t.view.physicalSize = const Size(390, 844) * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final b = FakeBackend(signedInAs: Role.owner, seed: true);
  final prices = LivePricesService(settings: b.settings, snapshots: b.priceSnapshots, clock: b.clock, fetch: (_) async => throw StateError('offline'));
  addTearDown(prices.dispose);
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(shop),
      dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
      pricesServiceProvider.overrideWithValue(prices),
      lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ...more,
    ],
    child: MaterialApp(
      theme: buildTheme(shop.colors),
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: !animate),
        child: Directionality(textDirection: TextDirection.rtl, child: w!),
      ),
      home: Scaffold(body: home),
    ),
  ));
  await t.pump(const Duration(seconds: 1));
  return b;
}

/// A [w] x [h] PNG: flat colour, or noise (hard to squeeze).
Future<Uint8List> _png(int w, int h, {bool noise = false}) async {
  final px = Uint8List(w * h * 4);
  final r = Random(7);
  for (var i = 0; i < px.length; i += 4) {
    px[i] = noise ? r.nextInt(256) : 180;
    px[i + 1] = noise ? r.nextInt(256) : 140;
    px[i + 2] = noise ? r.nextInt(256) : 60;
    px[i + 3] = 255;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(px);
  final desc = ui.ImageDescriptor.raw(buffer, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  final image = (await codec.getNextFrame()).image;
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

Future<(int, int)> _size(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  return (image.width, image.height);
}

void main() {
  group('month summary: «ل.س» on the left', () {
    setUp(() {
      DispCur.cur = DisplayCurrency.syp;
      DispCur.rate = 13000;
    });
    tearDown(() {
      DispCur.cur = DisplayCurrency.usd;
      DispCur.rate = 1;
    });

    testWidgets('Saudi base in the lira: every amount reads «ل.س 1,234», the symbol small', (t) async {
      await _pump(t, _syrian, const SingleChildScrollView(child: MonthSummary()));
      final texts = [for (final e in find.textContaining('ل.س').evaluate()) e.widget as Text];
      expect(texts, isNotEmpty);
      for (final w in texts) {
        // Drawn as «ل.س N» in a left-to-right isolate (2026-12-30, the
        // symbol small as on the home prices card).
        final plain = w.textSpan!.toPlainText().replaceAll(RegExp('[\u2066\u2067\u2069]'), '');
        expect(RegExp(r'ل\.س (?:[−+-] ?)?[0-9★]').hasMatch(plain), isTrue, reason: plain);
        final spans = (w.textSpan! as TextSpan).children!.whereType<TextSpan>();
        final sym = spans.firstWhere((s) => s.text?.contains('ل.س') ?? false);
        expect(sym.style!.fontSize, lessThan(w.style!.fontSize! * .6));
      }
    });

    testWidgets('Dar Dahab: dollars after the number, as before', (t) async {
      DispCur.cur = DisplayCurrency.usd;
      await _pump(t, _darDahab, const SingleChildScrollView(child: MonthSummary()));
      expect(find.textContaining('ل.س'), findsNothing);
      final net = find.descendant(of: find.byKey(const ValueKey('monthSummaryNet')), matching: find.textContaining(r'$'));
      expect((net.evaluate().single.widget as Text).data, endsWith(r' $'));
    });
  });

  group('home header: the date and grams stay on «شراء» and «تبديل»', () {
    for (final animate in [false, true]) {
      testWidgets('tapping the segments (motion ${animate ? 'on' : 'off'})', (t) async {
        await _pump(t, _syrian, const SalesScreen(), animate: animate);
        for (final seg in ['شراء', 'تبديل', 'بيع', 'شراء', 'تبديل']) {
          await t.tap(find.descendant(of: find.byWidgetPredicate((w) => w is SegControl), matching: find.text(seg)).first);
          for (var i = 0; i < 6; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          expect(find.byKey(const ValueKey('periodDate')).hitTestable(), findsOneWidget, reason: seg);
          expect(find.byKey(const ValueKey('periodNet')).hitTestable(), findsOneWidget, reason: seg);
        }
      });
    }

    testWidgets('Dar Dahab: no pill, as before', (t) async {
      await _pump(t, _darDahab, const SalesScreen());
      expect(find.byKey(const ValueKey('periodDate')), findsNothing);
    });
  });

  group('account picture', () {
    test('shrink: the middle square, 320 px, WebP, at most 90 KB', () async {
      final wide = await _png(1600, 900);
      final out = await shrinkAvatar(wide);
      expect(out, isNotNull);
      expect(String.fromCharCodes(out!.sublist(8, 12)), 'WEBP');
      expect(out.length, lessThanOrEqualTo(AvatarStore.maxBytes));
      expect(await _size(out), (avatarSide, avatarSide));
      // Noise squeezes worst: the quality steps down until it fits.
      final hard = await shrinkAvatar(await _png(1200, 1200, noise: true), maxBytes: 20 * 1024);
      expect(hard!.length, lessThanOrEqualTo(20 * 1024));
      // Small pictures are never enlarged.
      expect(await _size((await shrinkAvatar(await _png(120, 200)))!), (120, 120));
      expect(await shrinkAvatar(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('store: kept on the device when the server refuses; removed stays removed', () async {
      var serverHas = false;
      final s = AvatarStore(upload: (_, _) async => throw StateError('403'), download: (_) async => serverHas ? Uint8List(4) : null);
      final pic = Uint8List.fromList([9, 9, 9]);
      expect(await s.save('u1', pic), isFalse);
      expect(await s.read('u1'), pic);
      serverHas = true;
      await s.clear('u1');
      expect(await s.read('u1'), isNull);
      final up = AvatarStore(upload: (_, _) async {});
      expect(await up.save('u2', pic), isTrue);
      expect(AvatarStore.pathOf('u2'), 'avatars/u2.webp');
    });

    testWidgets('Saudi base: add from the sheet, shown in the chip, removed again', (t) async {
      final png = await t.runAsync(() => _png(800, 600));
      Future<Uint8List?> pick({required bool camera}) async => png;
      final b = await _pump(
        t,
        _syrian,
        const Align(alignment: Alignment.topCenter, child: AccountChip()),
        more: [avatarPickerProvider.overrideWithValue(pick), avatarCameraProvider.overrideWithValue(true)],
      );
      expect(find.byKey(const ValueKey('avatarPicture')), findsNothing);
      await t.tap(find.byType(AccountChip));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('avatarEdit')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('avatarEdit')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('avatar_camera')), findsOneWidget);
      expect(find.byKey(const ValueKey('avatar_remove')), findsNothing);
      await t.tap(find.byKey(const ValueKey('avatar_gallery')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
      // In the sheet and in the chip behind it.
      expect(find.byKey(const ValueKey('avatarPicture')), findsNWidgets(2));
      final uid = b.auth.current.user!.id;
      final kept = await t.runAsync(() => b.avatars.read(uid));
      expect(kept!.length, lessThanOrEqualTo(AvatarStore.maxBytes));
      await t.tap(find.byKey(const ValueKey('avatarEdit')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('avatar_remove')));
      await t.pumpAndSettle();
      await t.tap(find.text('إزالة').last);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('avatarPicture')), findsNothing);
    });

    testWidgets('Dar Dahab: the letter only, nothing to tap', (t) async {
      await _pump(t, _darDahab, const Align(alignment: Alignment.topCenter, child: AccountChip()));
      await t.tap(find.byType(AccountChip));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('avatarEdit')), findsNothing);
    });
  });
}
