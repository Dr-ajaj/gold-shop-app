import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/bottom_nav.dart';
import 'package:gold_shop_app/app/desktop_panel.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/reports/reports_screen.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/widgets/force_update_gate.dart';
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

  Future<FakeBackend> pumpApp(WidgetTester tester, {Role? as, Size size = const Size(393, 852), JsonFetcher? latestJson, String version = '1.2.7', int build = 0}) async {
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
          appVersionProvider.overrideWithValue(version),
          appBuildProvider.overrideWithValue(build),
          // Offline by default: the forced-update gate fails open.
          updateCheckerProvider.overrideWithValue(
            UpdateChecker(platformKey: 'ios', fetch: latestJson ?? (_) async => throw const SocketException('offline')),
          ),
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
    expect(find.textContaining('غير مسجّل في المحل'), findsOneWidget);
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

  testWidgets('الورشة tab shows in the bar with a small lock until opened', (tester) async {
    await pumpApp(tester, as: Role.owner);
    expect(find.descendant(of: find.byType(BottomNav), matching: find.text('الورشة')), findsOneWidget);
    expect(find.descendant(of: find.byType(BottomNav), matching: find.byKey(const ValueKey('lockBadge'))), findsOneWidget);
    await tester.tap(find.text('الورشة'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('الورشة مقفلة لهذا المحل. هذا شكلها فقط، والأرقام أمثلة.'), findsOneWidget);
  });

  group('tab bar (RTL)', () {
    String selectedTab(WidgetTester tester) => tester
        .widget<Semantics>(
          find.descendant(of: find.byType(BottomNav), matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.selected == true)).first,
        )
        .properties
        .label!;
    // Horizontal offset (fraction of the width) of the tab container slot of [page].
    double slideOf(WidgetTester tester, Type page) => tester
        .widgetList<FractionalTranslation>(find.ancestor(of: find.byType(page), matching: find.byType(FractionalTranslation)))
        .map((w) => w.translation.dx)
        .firstWhere((dx) => dx != 0, orElse: () => 0);

    testWidgets('a horizontal swipe does not switch tabs', (tester) async {
      await pumpApp(tester, as: Role.owner);
      expect(selectedTab(tester), 'الرئيسية');
      await tester.dragFrom(const Offset(200, 420), const Offset(160, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(selectedTab(tester), 'الرئيسية');
      await tester.dragFrom(const Offset(200, 420), const Offset(-160, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(selectedTab(tester), 'الرئيسية');
    });

    testWidgets('tapping a tab slides it in from its bar side', (tester) async {
      await pumpApp(tester, as: Role.owner);
      await tester.tap(find.descendant(of: find.byType(BottomNav), matching: find.text('التقارير')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(slideOf(tester, ReportsScreen), lessThan(0), reason: 'reports sits left of home in RTL');
      await tester.pump(const Duration(seconds: 1));
      expect(selectedTab(tester), 'التقارير');
    });
  });

  group('desktop layout', () {
    testWidgets('>= 1000 px: side panel, no bottom bar', (tester) async {
      await pumpApp(tester, as: Role.owner, size: const Size(1440, 900));
      expect(find.byType(DesktopSidePanel), findsOneWidget);
      expect(find.byType(BottomNav), findsNothing);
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

    testWidgets('phone width: bottom bar', (tester) async {
      await pumpApp(tester, as: Role.owner, size: const Size(390, 844));
      expect(find.byType(BottomNav), findsOneWidget);
      expect(find.byType(DesktopSidePanel), findsNothing);
      expect(find.byKey(const ValueKey('desktopSideColumn')), findsNothing);
    });

    testWidgets('iPad portrait (< 1000) is the phone layout; rotating switches live', (tester) async {
      await pumpApp(tester, as: Role.owner, size: const Size(834, 1194));
      expect(find.byType(BottomNav), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(DesktopSidePanel), findsNothing);
      expect(find.byKey(const ValueKey('desktopSideColumn')), findsNothing);

      tester.view.physicalSize = const Size(1194, 834); // landscape
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(DesktopSidePanel), findsOneWidget);
      expect(find.byType(BottomNav), findsNothing);

      tester.view.physicalSize = const Size(834, 1194); // back to portrait
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(BottomNav), findsOneWidget);
      expect(find.byType(DesktopSidePanel), findsNothing);
    });
  });

  group('forced update', () {
    String latest(String v) =>
        '{"version":"$v","page_url":"https://example.test/dar_dahab/","platforms":{"ios":{"version":"$v","url":"https://example.test/a.ipa"}}}';

    testWidgets('a newer published version blocks the app with «تحديث مطلوب»', (tester) async {
      await pumpApp(tester, as: Role.owner, version: '1.2.5', latestJson: (_) async => latest('1.2.7'));
      await tester.pump();
      expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget);
      expect(find.text('تحديث مطلوب'), findsOneWidget);
      expect(find.text('تحديث التطبيق'), findsOneWidget);
      // The app underneath cannot be used.
      await tester.tap(find.text('الإعدادات'), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget);
    });

    testWidgets('same or older published version: no block', (tester) async {
      await pumpApp(tester, as: Role.owner, version: '1.2.7', latestJson: (_) async => latest('1.2.7'));
      await tester.pump();
      expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
      expect(find.text('الرئيسية'), findsOneWidget);
    });

    String latestB(String v, int b, {String legacy = '1.2.8'}) =>
        '{"version":"$v","build":$b,"page_url":"https://example.test/dar_dahab/","platforms":{"ios":{"version":"$legacy","display_version":"$v","build":$b,"url":"https://example.test/a.ipa"}}}';

    testWidgets('build numbers decide: 1.0.0 (build 12) is newer than 1.2.7 (build 11)', (tester) async {
      await pumpApp(tester, as: Role.owner, version: '1.2.7', build: 11, latestJson: (_) async => latestB('1.0.0', 12));
      await tester.pump();
      expect(find.byKey(const ValueKey('updateRequired')), findsOneWidget);
      // Shows the real (display) version, not the legacy bridge value.
      expect(find.text('v1.2.7  ←  v1.0.0'), findsOneWidget);
    });

    testWidgets('a reset version name never blocks a newer build', (tester) async {
      // Installed 1.0.0+12, manifest still the old 1.2.7 (build 11).
      await pumpApp(tester, as: Role.owner, version: '1.0.0', build: 12, latestJson: (_) async => latestB('1.2.7', 11, legacy: '1.2.7'));
      await tester.pump();
      expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
      expect(find.text('الرئيسية'), findsOneWidget);
    });

    testWidgets('same build: no block', (tester) async {
      await pumpApp(tester, as: Role.owner, version: '1.0.0', build: 12, latestJson: (_) async => latestB('1.0.0', 12));
      await tester.pump();
      expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
    });

    testWidgets('offline: fails open', (tester) async {
      await pumpApp(tester, as: Role.owner, version: '1.0.0');
      await tester.pump();
      expect(find.byKey(const ValueKey('updateRequired')), findsNothing);
      expect(find.text('الرئيسية'), findsOneWidget);
    });

    test('iOS opens the download page, others the file', () {
      const info = UpdateInfo(version: '1.2.7', pageUrl: 'https://p/', downloadUrl: 'https://f.apk');
      expect(updateTarget(info, 'dar_dahab', ios: true), 'https://p/');
      expect(updateTarget(info, 'dar_dahab', ios: false), 'https://f.apk');
      expect(updateTarget(const UpdateInfo(version: '1'), 'dar_dahab', ios: true), 'https://dr-ajaj.github.io/dardahab/');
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
