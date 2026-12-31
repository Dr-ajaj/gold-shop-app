/// «حساب العرض» (Saudi sample) windows: ✕ on every window, the شراء summary
/// beside the list, الإعدادات tab back to its list, save message in المخزون —
/// and none of it in a real shop.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/pages/stock_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

class _NoBio implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

const _desktop = Size(1440, 900), _phone = Size(390, 844);
final _x = find.byKey(const ValueKey('closeX'));

void main() {
  final shop = ShopConfig.fromJson(
    'dar_dahab',
    (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
  );

  Future<FakeBackend> open(WidgetTester t, Size size, {required bool showcase}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final f = FakeBackend(signedInAs: Role.owner, showcase: showcase, openTools: true);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(shop),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
          biometricProvider.overrideWithValue(_NoBio()),
          appVersionProvider.overrideWithValue('1.2.6'),
          updateCheckerProvider.overrideWithValue(UpdateChecker(fetch: (_) async => throw const SocketException('offline'))),
          dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        ],
        child: MediaQuery(
          data: MediaQueryData(size: size, disableAnimations: true),
          child: GoldShopApp(router: buildRouter(auth: f.auth)),
        ),
      ),
    );
    await t.settle();
    return f;
  }

  Future<void> tab(WidgetTester t, String label) async {
    await t.tap(find.text(label).last);
    await t.settle();
  }

  Future<void> openStock(WidgetTester t) async {
    await tab(t, 'الإعدادات');
    await t.tap(find.byKey(const ValueKey('groupHeader_tools')));
    await t.settle();
    await t.tap(find.byKey(const ValueKey('row_المخزون')));
    await t.settle();
    expect(find.byType(StockPage), findsOneWidget);
  }

  for (final showcase in [true, false]) {
    final who = showcase ? 'sample' : 'real shop';
    final x = showcase ? findsOneWidget : findsNothing;

    testWidgets('$who: شراء summary column on desktop', (t) async {
      await open(t, _desktop, showcase: showcase);
      await tab(t, 'شراء');
      final summary = find.byKey(const ValueKey('buySummary'));
      expect(summary, findsOneWidget);
      Finder within(String k) => find.descendant(of: find.byKey(ValueKey(k)), matching: summary);
      expect(within('desktopSideColumn'), x);
      expect(within('desktopMainColumn'), showcase ? findsNothing : findsOneWidget);
    });

    for (final size in [_desktop, _phone]) {
      testWidgets('$who ${size.width.toInt()}: ✕ on big windows only', (t) async {
        await open(t, size, showcase: showcase);
        // Day picker (small): no ✕, a tap outside closes it.
        final cal = find.byIcon(Icons.calendar_today_outlined).first;
        await t.ensureVisible(cal);
        await t.settle();
        await t.tap(cal);
        await t.settle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(_x, findsNothing);
        await t.tapAt(const Offset(8, 8));
        await t.settle();
        expect(find.byType(Dialog), findsNothing);
        // The sale form: ✕ in the sample shop.
        await t.ensureVisible(find.text('+ بيع جديد'));
        await t.settle();
        await t.tap(find.text('+ بيع جديد'));
        await t.settle();
        expect(_x, x);
        if (size == _desktop) {
          // A tap outside closes the form in the sample shop only.
          await t.tapAt(const Offset(8, 8));
          await t.settle();
          expect(find.byType(Dialog), showcase ? findsNothing : findsOneWidget);
        } else if (showcase) {
          await t.ensureVisible(_x);
          await t.settle();
          await t.tap(_x);
          await t.settle();
          expect(_x, findsNothing);
          expect(find.text('+ بيع جديد'), findsOneWidget);
        }
      });

      testWidgets('$who ${size.width.toInt()}: الإعدادات tab inside المخزون', (t) async {
        await open(t, size, showcase: showcase);
        await openStock(t);
        // The navigation item itself, not the page's own back button.
        await t.tap(find.byIcon(Icons.settings_rounded));
        await t.settle();
        expect(find.byType(StockPage), showcase ? findsNothing : findsOneWidget);
        if (showcase) expect(find.byType(SettingsScreen), findsOneWidget);
      });
    }

    testWidgets('$who: confirm dialog has no ✕, a tap outside cancels', (t) async {
      final f = await open(t, _phone, showcase: showcase);
      await tab(t, 'الإعدادات');
      final out = find.text('تسجيل الخروج');
      await t.ensureVisible(out);
      await t.settle();
      await t.tap(out);
      await t.settle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(_x, findsNothing);
      await t.tapAt(const Offset(8, 8));
      await t.settle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(f.auth.current.status, AuthStatus.signedIn);
    });

    testWidgets('$who: saving the opening stock', (t) async {
      final f = await open(t, _phone, showcase: showcase);
      // Opening grams are typed per branch.
      f.branches?.show(BranchStore.olaya);
      await openStock(t);
      final save = find.byKey(const ValueKey('saveOpening24'));
      if (!showcase) return expect(save, findsNothing);
      // The cards are folded: a tap opens one.
      await t.tap(find.byKey(const ValueKey('karatFold24')));
      await t.settle();
      // Once stored the field is hidden; the pencil brings it back.
      expect(save, findsNothing);
      await t.tap(find.byKey(const ValueKey('editOpening24')));
      await t.settle();
      await t.enterText(find.byKey(const ValueKey('opening24')), '123.5');
      await t.settle();
      await t.ensureVisible(save);
      await t.settle();
      await t.tap(save);
      await t.settle();
      expect(find.text('تم حفظ رصيد عيار 24 ✓'), findsOneWidget);
      expect(find.byKey(const ValueKey('editOpening24')), findsOneWidget);
      expect(save, findsNothing);
      final c = ProviderScope.containerOf(t.element(find.byType(StockPage)));
      expect(c.read(stockOpeningProvider).value![24], 123.5);
    });
  }
}

extension on WidgetTester {
  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await pump(const Duration(milliseconds: 60));
    }
  }
}
