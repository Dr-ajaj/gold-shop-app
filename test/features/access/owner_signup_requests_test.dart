import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/password_field.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/auth/login_screen.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

Future<void> _pump(WidgetTester t, FakeBackend f, Widget screen) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
      ],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await t.pump();
  await t.pump(const Duration(milliseconds: 50));
}

/// Owner backend with one code request (coder@x.com) and one plain sign-up (new@x.com).
Future<FakeBackend> _withRequests() async {
  final f = FakeBackend(signedInAs: Role.owner);
  final code = await f.invites.create();
  await f.auth.signOut();
  await f.auth.signUpWithEmail('coder@x.com', 'secret1');
  await expectLater(f.auth.signInWithEmail('coder@x.com', 'secret1'), throwsA(isA<AuthException>()));
  await f.invites.redeem(code);
  await f.auth.signOut();
  await f.auth.signUpWithEmail('new@x.com', 'secret1');
  f.auth.signInAs(Role.owner);
  return f;
}

void main() {
  group('owner sees sign-ups in «طلبات الانضمام»', () {
    test('JoinRequest.fromJson: source (older servers send none → code)', () {
      expect(JoinRequest.fromJson({'user_id': 'a', 'email': 'a@x.com'}).source, JoinSource.code);
      expect(JoinRequest.fromJson({'user_id': 'a', 'email': 'a@x.com', 'source': 'code'}).isSignup, isFalse);
      final s = JoinRequest.fromJson({'user_id': 'b', 'email': 'b@x.com', 'requested_at': '2026-12-02T10:00:00Z', 'source': 'signup'});
      expect(s.isSignup, isTrue);
      expect(s.requestedAt, isNotNull);
    });

    test('sign-up listed; approve makes a member, reject hides it', () async {
      final f = await _withRequests();
      final reqs = await f.invites.requests();
      expect({for (final r in reqs) r.email: r.source}, {'coder@x.com': JoinSource.code, 'new@x.com': JoinSource.signup});

      await expectLater(f.invites.approve(fakeUserId('new@x.com'), Role.owner), throwsA(isA<DataException>()));
      await f.invites.approve(fakeUserId('new@x.com'), Role.viewer);
      expect(f.membersT.values.where((m) => m.email == 'new@x.com').single.role, Role.viewer);
      expect((await f.invites.requests()).map((r) => r.email), ['coder@x.com']);

      await f.auth.signOut();
      await f.auth.signUpWithEmail('no@x.com', 'secret1');
      f.auth.signInAs(Role.owner);
      await f.invites.reject(fakeUserId('no@x.com'));
      expect((await f.invites.requests()).map((r) => r.email), ['coder@x.com']);
      await expectLater(f.invites.reject(fakeUserId('no@x.com')), throwsA(isA<DataException>()));
    });

    test('unconfirmed and developer-rejected accounts are not listed', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      f.admin.pending
        ..add(PendingUser(id: 'u1', email: 'unconf@x.com', createdAt: DateTime(2026, 11, 5)))
        ..add(PendingUser(id: 'u2', email: 'devno@x.com', createdAt: DateTime(2026, 11, 5), confirmed: true));
      f.admin.rejected.add('u2');
      expect(await f.invites.requests(), isEmpty);
      await expectLater(f.invites.approve('u1', Role.sales), throwsA(isA<DataException>()));
    });

    testWidgets('staff list: sign-up shows e-mail + «سجّل بالبرنامج», code item unchanged', (t) async {
      final f = await _withRequests();
      await _pump(t, f, const EmployeesPage());
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('joinRequests')), findsOneWidget);
      expect(find.text('new@x.com'), findsOneWidget);
      expect(find.text('coder@x.com'), findsOneWidget);
      expect(find.byKey(ValueKey('jrSignup_${fakeUserId('new@x.com')}')), findsOneWidget);
      expect(find.byKey(ValueKey('jrSignup_${fakeUserId('coder@x.com')}')), findsNothing);
      expect(find.text('سجّل بالبرنامج'), findsOneWidget);

      await t.tap(find.byKey(ValueKey('jrOk_${fakeUserId('new@x.com')}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('jrSave')));
      await t.pumpAndSettle();
      expect(find.text('سجّل بالبرنامج'), findsNothing);
      expect(f.membersT.values.where((m) => m.email == 'new@x.com').single.role, Role.sales);
    });
  });

  group('password eye', () {
    testWidgets('hidden by default; the eye toggles it with an accessible label', (t) async {
      final handle = t.ensureSemantics();
      final ctl = TextEditingController(text: 'secret');
      addTearDown(ctl.dispose);
      await t.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: Center(child: SizedBox(width: 300, child: PasswordField(controller: ctl, toggleKey: const ValueKey('eye'))))),
        ),
      ));
      bool obscured() => t.widget<TextField>(find.byType(TextField)).obscureText;
      expect(obscured(), isTrue);
      expect(find.byTooltip(PasswordField.showLabel), findsOneWidget);
      expect(t.getSemantics(find.byKey(const ValueKey('eye'))).tooltip, PasswordField.showLabel);
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('eye')));
      await t.pump();
      expect(obscured(), isFalse);
      expect(find.byTooltip(PasswordField.hideLabel), findsOneWidget);
      expect(t.getSemantics(find.byKey(const ValueKey('eye'))).tooltip, PasswordField.hideLabel);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
      expect(ctl.text, 'secret');

      await t.tap(find.byKey(const ValueKey('eye')));
      await t.pump();
      expect(obscured(), isTrue);

      // RTL: the eye sits at the end of the field (its left side).
      final field = t.getRect(find.byType(TextField));
      final eye = t.getCenter(find.byKey(const ValueKey('eye')));
      expect(eye.dx, lessThan(field.center.dx));
      handle.dispose();
    });

    testWidgets('login form: password field has the eye', (t) async {
      await _pump(t, FakeBackend(), const LoginScreen());
      await t.tap(find.text('الدخول بالإيميل'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(PasswordField), findsOneWidget);
      final pass = find.descendant(of: find.byType(PasswordField), matching: find.byType(TextField));
      await t.enterText(pass, 'Secret123');
      expect(t.widget<TextField>(pass).obscureText, isTrue);
      await t.tap(find.byKey(const ValueKey('loginPassEye')));
      await t.pump();
      expect(t.widget<TextField>(pass).obscureText, isFalse);
    });
  });
}
