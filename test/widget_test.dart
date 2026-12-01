import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/desktop_panel.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/app/tab_transitions.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:gold_shop_app/features/sales/sales_screen.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';

void main() {
  final shop = ShopConfig.fromJson(
    'dar_dahab',
    (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>(),
  );

  test('shop.json of customer #1', () {
    expect(shop.nameAr, 'دار دهب');
    expect(shop.customerNo, 1);
    expect(shop.supabaseUrl, 'https://llzpjbbgmauobyykajtg.supabase.co');
    expect(shop.hasBackend, isTrue); // url + anon key come from shop.json
    expect(shop.supabaseAnonKey, startsWith('sb_publishable_'));
    expect(shop.googleEnabled, isFalse);
    expect(shop.colors.primary.toARGB32(), 0xFFC9A44A);
  });

  Future<FakeBackend> pumpApp(WidgetTester tester, {Role? as, Size size = const Size(393, 852)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = FakeBackend(signedInAs: as);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(shop),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
          biometricProvider.overrideWithValue(_NoBiometric()),
          dataBackendProvider.overrideWithValue(DataBackend.fake(fake)),
        ],
        child: GoldShopApp(router: buildRouter(auth: fake.auth)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return fake;
  }

  testWidgets('nothing but the login gate before sign-in; e-mail login', (tester) async {
    await pumpApp(tester);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('الدخول بحساب Apple متاح بالنسخة المدفوعة'), findsOneWidget);
    expect(find.text('الرئيسية'), findsNothing);
    expect(find.text('الدخول بحساب Google'), findsNothing); // google_enabled=false
    await tester.tap(find.text('الدخول بالإيميل'));
    await tester.pump();
    expect(find.textContaining('حسابات التجربة'), findsNothing);
    expect(find.text('إنشاء حساب'), findsOneWidget);
    expect(find.text('نسيت كلمة السر'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'nobody@x.com');
    await tester.enterText(find.byType(TextField).last, 'pw');
    await tester.tap(find.text('دخول'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('مو مسجّل بالمحل'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'layla@dardahab.com');
    await tester.tap(find.text('دخول'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('التقارير'), findsWidgets);
  });

  testWidgets('sales role does not see the reports tab', (tester) async {
    await pumpApp(tester, as: Role.sales);
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(find.text('الزبائن'), findsOneWidget);
    expect(find.text('التقارير'), findsNothing);
  });

  testWidgets('wide screens use a navigation rail', (tester) async {
    await pumpApp(tester, as: Role.owner, size: const Size(1200, 800));
    expect(find.byType(NavigationRail), findsOneWidget);
  });

  group('tab swipe (RTL)', () {
    String selectedTab(WidgetTester tester) => tester
        .widget<Semantics>(
          find.descendant(of: find.byType(BottomNav), matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected == true)).first,
        )
        .properties
        .label!;
    double tabX(WidgetTester tester, String label) =>
        tester.getCenter(find.descendant(of: find.byType(BottomNav), matching: find.text(label))).dx;
    // Horizontal offset (fraction of the width) of the tab container slot of [page].
    double slideOf(WidgetTester tester, Type page) => tester
        .widgetList<FractionalTranslation>(find.ancestor(of: find.byType(page), matching: find.byType(FractionalTranslation)))
        .map((w) => w.translation.dx)
        .firstWhere((dx) => dx != 0, orElse: () => 0);

    testWidgets('finger to the right → the tab on the LEFT, sliding in from the left', (tester) async {
      await pumpApp(tester, as: Role.owner);
      expect(selectedTab(tester), 'الرئيسية');
      expect(tabX(tester, 'التقارير'), lessThan(tabX(tester, 'الرئيسية'))); // bar runs right-to-left

      await tester.dragFrom(const Offset(200, 420), const Offset(160, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(slideOf(tester, ReportsScreen), lessThan(0), reason: 'enters from the left, following the finger');
      await tester.pump(const Duration(seconds: 1));
      expect(selectedTab(tester), 'التقارير');

      // Finger to the left → the tab on the RIGHT (back home), from the right.
      await tester.dragFrom(const Offset(200, 420), const Offset(-160, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(slideOf(tester, SalesScreen), greaterThan(0), reason: 'enters from the right, following the finger');
      await tester.pump(const Duration(seconds: 1));
      expect(selectedTab(tester), 'الرئيسية');

      // Home is the right-most tab: nothing further right.
      await tester.dragFrom(const Offset(200, 420), const Offset(-160, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(selectedTab(tester), 'الرئيسية');
    });

    test('swipeTarget', () {
      // RTL: index 0 on the right.
      expect(swipeTarget(selected: 0, count: 4, fingerToRight: true, rtl: true), 1);
      expect(swipeTarget(selected: 1, count: 4, fingerToRight: false, rtl: true), 0);
      expect(swipeTarget(selected: 0, count: 4, fingerToRight: false, rtl: true), isNull);
      expect(swipeTarget(selected: 3, count: 4, fingerToRight: true, rtl: true), isNull);
      // LTR: index 0 on the left.
      expect(swipeTarget(selected: 1, count: 4, fingerToRight: true, rtl: false), 0);
      expect(swipeTarget(selected: 1, count: 4, fingerToRight: false, rtl: false), 2);
    });
  });

  group('desktop layout', () {
    testWidgets('>= 1000 px: side panel, no bottom bar, no swipe', (tester) async {
      await pumpApp(tester, as: Role.owner, size: const Size(1440, 900));
      expect(find.byType(DesktopSidePanel), findsOneWidget);
      expect(find.byType(BottomNav), findsNothing);
      expect(find.byType(TabSwipe), findsNothing);
      // Prices / summary column beside the sales list.
      expect(find.byKey(const ValueKey('desktopSideColumn')), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopMainColumn')), findsOneWidget);
      final side = tester.getCenter(find.byKey(const ValueKey('desktopSideColumn')));
      final main = tester.getCenter(find.byKey(const ValueKey('desktopMainColumn')));
      expect(side.dx, greaterThan(main.dx)); // reading-start (right) side in RTL
      // Panel sits on the right in RTL.
      expect(tester.getCenter(find.byType(DesktopSidePanel)).dx, greaterThan(1000));

      // + بيع جديد opens a centred dialog (max 560 wide) instead of an inline card.
      await tester.tap(find.text('+ بيع جديد'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.getSize(find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first).width, lessThanOrEqualTo(560));
      final cancel = find.descendant(of: find.byType(Dialog), matching: find.text('إلغاء')).last;
      await tester.ensureVisible(cancel);
      await tester.pump();
      await tester.tap(cancel);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('+ بيع جديد'), findsOneWidget);
    });

    testWidgets('phone and tablet widths keep their layouts', (tester) async {
      await pumpApp(tester, as: Role.owner, size: const Size(390, 844));
      expect(find.byType(BottomNav), findsOneWidget);
      expect(find.byType(DesktopSidePanel), findsNothing);
      expect(find.byType(TabSwipe), findsOneWidget);
      expect(find.byKey(const ValueKey('desktopSideColumn')), findsNothing);
    });

    testWidgets('tablet (700–999 px) keeps the compact rail', (tester) async {
      await pumpApp(tester, as: Role.owner, size: const Size(900, 1100));
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(DesktopSidePanel), findsNothing);
      expect(find.byType(TabSwipe), findsOneWidget);
    });
  });

  test('redirect rules', () {
    const out = AuthState.signedOut();
    expect(authRedirect(out, '/main'), '/login');
    expect(authRedirect(const AuthState.unknown(), '/main'), '/splash');
    const sales = AuthState(AuthStatus.signedIn, user: AppUser(id: 'u', email: 'e', role: Role.sales));
    expect(authRedirect(sales, '/reports'), '/main');
    expect(authRedirect(sales, '/login'), '/main');
    expect(authRedirect(sales, '/customers'), isNull);
  });
}

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}
