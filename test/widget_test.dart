import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/data/data.dart';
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
