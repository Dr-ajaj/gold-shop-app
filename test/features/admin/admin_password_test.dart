import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/password_field.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/admin/admin_password.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

Future<void> pump(WidgetTester t, FakeBackend f, Widget home) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [shopConfigProvider.overrideWithValue(shop), dataBackendProvider.overrideWithValue(DataBackend.fake(f)), lockStoreProvider.overrideWithValue(InMemoryLockStore())],
      child: MaterialApp(
        theme: buildTheme(shop.colors),
        locale: const Locale('ar'),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: home,
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  group('fake admin_set_password', () {
    test('developer only; length, unknown account, confirm', () async {
      final owner = FakeBackend(signedInAs: Role.owner);
      await expectLater(owner.admin.setPassword(userId: 'u-samer', password: 'abcdef'), throwsA(DataException.permission));
      expect(owner.admin.passwordSets, isEmpty);

      final f = FakeBackend()..auth.signInAsDeveloper();
      await expectLater(f.admin.setPassword(userId: 'u-samer', password: '12345'), throwsA(weakPasswordError));
      await expectLater(f.admin.setPassword(userId: 'nobody', password: '123456'), throwsA(DataException.notFound));
      await f.admin.setPassword(userId: 'u-samer', password: '123456');
      expect(f.admin.passwordSets.single, (userId: 'u-samer', password: '123456', confirmEmail: false));

      f.admin.unconfirmed.add(const UnconfirmedUser(id: 'u9', email: 'nine@x.com', createdAt: null));
      await f.admin.setPassword(userId: 'u9', password: 'abcdef', confirmEmail: true);
      expect(f.admin.unconfirmed, isEmpty);
    });
  });

  group('«تغيير كلمة السر» (developer panel)', () {
    Future<FakeBackend> dev(WidgetTester t, {void Function(FakeBackend f)? seed}) async {
      final f = FakeBackend()..auth.signInAsDeveloper();
      seed?.call(f);
      await pump(t, f, const AdminScreen());
      await t.tap(find.text('الموظفون'));
      await t.pumpAndSettle();
      return f;
    }

    Future<void> fill(WidgetTester t, String a, String b) async {
      await t.enterText(find.byKey(const ValueKey('pwNew')), a);
      await t.enterText(find.byKey(const ValueKey('pwRepeat')), b);
      await t.tap(find.byKey(const ValueKey('pwSave')));
      await t.pumpAndSettle();
    }

    testWidgets('member sheet: validation, then the RPC with the new password', (t) async {
      final f = await dev(t);
      final samer = f.membersT.values.firstWhere((m) => m.email == 'samer@dardahab.com');
      await t.tap(find.byKey(ValueKey('am_${samer.id}')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('amPassword')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pwDialog')), findsOneWidget);
      expect(find.text('samer@dardahab.com'), findsWidgets);
      // a member's confirmation is unknown → the checkbox is offered, off
      expect(find.byKey(const ValueKey('pwConfirmEmail')), findsOneWidget);
      // the eye component is reused for both fields
      expect(find.byType(PasswordField), findsNWidgets(2));

      await fill(t, '12345', '12345');
      expect(find.text(weakPasswordError.messageAr), findsOneWidget);
      await fill(t, 'abcdef', 'abcdeg');
      expect(find.text('التأكيد ما بيطابق كلمة السر'), findsOneWidget);
      expect(f.admin.passwordSets, isEmpty);

      await fill(t, 'Dahab2026', 'Dahab2026');
      expect(f.admin.passwordSets.single, (userId: samer.userId!, password: 'Dahab2026', confirmEmail: false));
      expect(find.byKey(const ValueKey('pwDialog')), findsNothing);
      expect(find.text('تغيّرت كلمة السر ✓'), findsOneWidget);
    });

    testWidgets('unconfirmed sign-up: menu, «تأكيد الإيميل كمان» confirms too', (t) async {
      final f = await dev(
        t,
        seed: (f) => f.admin.unconfirmed.add(const UnconfirmedUser(id: 'u9', email: 'nine@x.com', createdAt: null)),
      );
      expect(find.byKey(const ValueKey('confirm_u9')), findsOneWidget); // separate «تأكيد الحساب» stays
      await t.tap(find.byKey(const ValueKey('acctMenu_u9')));
      await t.pumpAndSettle();
      expect(find.text('تغيير كلمة السر'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('acctPw_u9')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('pwConfirmEmail')));
      await t.pump();
      await fill(t, 'secret1', 'secret1');
      expect(f.admin.passwordSets.single, (userId: 'u9', password: 'secret1', confirmEmail: true));
      expect(f.admin.unconfirmed, isEmpty);
      expect(find.byKey(const ValueKey('noUnconfirmed')), findsOneWidget);
    });

    testWidgets('pending sign-up (confirmed): no confirm checkbox; cancel sends nothing', (t) async {
      final f = await dev(
        t,
        seed: (f) => f.admin.pending.add(PendingUser(id: 'p1', email: 'p1@x.com', createdAt: f.clock.now(), confirmed: true)),
      );
      await t.tap(find.byKey(const ValueKey('acctMenu_p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('acctPw_p1')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pwConfirmEmail')), findsNothing);
      await t.tap(find.text('إلغاء'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('pwDialog')), findsNothing);
      expect(f.admin.passwordSets, isEmpty);
    });

    testWidgets('«المتصلين» rows have it too', (t) async {
      final f = await dev(t);
      await t.tap(find.text('المتصلين'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('acctMenu_u-layla')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('acctPw_u-layla')));
      await t.pumpAndSettle();
      await fill(t, 'layla123', 'layla123');
      expect(f.admin.passwordSets.single.userId, 'u-layla');
    });

    testWidgets('server refusal is shown in the dialog', (t) async {
      final f = await dev(t);
      await t.tap(find.byKey(const ValueKey('am_m1')));
      await t.pumpAndSettle();
      f.membersT.remove('m1'); // the account vanished meanwhile
      await t.tap(find.byKey(const ValueKey('amPassword')));
      await t.pumpAndSettle();
      await fill(t, 'abcdef', 'abcdef');
      expect(find.text(DataException.notFound.messageAr), findsOneWidget);
      expect(find.byKey(const ValueKey('pwDialog')), findsOneWidget);
    });
  });

  group('owners / staff never see it', () {
    for (final role in [Role.owner, Role.manager, Role.sales, Role.viewer]) {
      testWidgets('${role.key}: no trace in settings or employees', (t) async {
        final f = FakeBackend(signedInAs: role);
        await pump(t, f, const Scaffold(body: SettingsScreen()));
        expect(find.byType(AdminAccountMenu), findsNothing);
        expect(find.byKey(const ValueKey('pwDialog')), findsNothing);
        if (role == Role.owner) {
          await pump(t, f, const Scaffold(body: EmployeesPage()));
          expect(find.byType(AdminAccountMenu), findsNothing);
          expect(find.byKey(const ValueKey('amPassword')), findsNothing);
          expect(find.textContaining('كلمة السر'), findsNothing);
        }
        await expectLater(f.admin.setPassword(userId: 'u-samer', password: 'abcdef'), throwsA(DataException.permission));
      });
    }
  });
}
