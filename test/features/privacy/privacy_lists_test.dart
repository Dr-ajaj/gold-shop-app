/// «وضع الخصوصية» (v1.35): while the numbers are hidden the developer must
/// not learn WHAT was sold / bought or HOW MANY operations exist — every
/// business list becomes one «البيانات مخفية» card, customer pickers list no
/// customers, and his writes are refused. Owners / staff are untouched; the
/// owner's «الدعم الفني» brings everything back live. The developer's member
/// row never shows in the owner's staff list.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/app/app.dart';
import 'package:gold_shop_app/app/router.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/header_chips.dart' as hdr;
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final _shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

class _NoBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

/// The developer holding an owner row (sees every screen of the shop).
const _devMember = AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true, memberId: 'm0'));

FakeBackend _asDeveloper() => FakeBackend()..auth.publish(_devMember);

Future<void> _pumpApp(WidgetTester t, FakeBackend f, {Size size = const Size(900, 2400)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(ProviderScope(
    overrides: [
      shopConfigProvider.overrideWithValue(_shop),
      lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      biometricProvider.overrideWithValue(_NoBiometric()),
      dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
      updateCheckerProvider.overrideWithValue(UpdateChecker(platformKey: 'android', fetch: (_) async => throw const SocketException('offline'))),
      hdr.freeExpiryProvider.overrideWith((ref) async => null),
    ],
    child: GoldShopApp(router: buildRouter(auth: f.auth)),
  ));
  await t.pump();
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 600));
}

Future<void> _tab(WidgetTester t, String label) async {
  await t.tap(find.text(label).last);
  await _settle(t);
}

/// Every piece of text in the tree.
List<String> _texts(WidgetTester t) => [for (final w in t.widgetList<RichText>(find.byType(RichText))) w.text.toPlainText()];

/// Item names, customer names, notes of the demo data.
final _demoNames = RegExp(r'طوق|خاتم|(^|[\s:·])عقد($|[\s·])|أبو خالد|أم سامر|0933|0944|صيانة الميزان|ضيافة|فاتورة تشرين');

List<String> _nameLeaks(WidgetTester t) => _texts(t).where(_demoNames.hasMatch).toList();

final _hidden = find.byKey(const ValueKey('hiddenData'));

void main() {
  tearDown(() => NumMask.on = false);

  group('developer, hidden', () {
    testWidgets('home: day list, month list, purchases → one placeholder each, no names', (t) async {
      await _pumpApp(t, _asDeveloper());
      expect(_hidden, findsOneWidget);
      expect(find.text(hiddenDataText), findsOneWidget);
      expect(_nameLeaks(t), isEmpty);
      // the summary layout stays (★★★ tiles)
      expect(find.byKey(const ValueKey('salesSummary')), findsOneWidget);

      await t.tap(find.text('شهري').first);
      await _settle(t);
      expect(_hidden, findsOneWidget);
      expect(_nameLeaks(t), isEmpty);

      for (final seg in ['شراء', 'تبديل']) {
        await t.tap(find.text(seg).first);
        await _settle(t);
        expect(_nameLeaks(t), isEmpty, reason: seg);
      }
      await t.tap(find.text('شراء').first);
      await _settle(t);
      expect(_hidden, findsOneWidget);
    });

    testWidgets('customers: placeholder, no names / rows; customer page hidden too', (t) async {
      await _pumpApp(t, _asDeveloper());
      await _tab(t, 'الزبائن');
      expect(_hidden, findsOneWidget);
      expect(_nameLeaks(t), isEmpty);
      expect(find.byKey(const ValueKey('cust_c1')), findsNothing);
      // search reveals nothing either
      await t.enterText(find.byKey(const ValueKey('cSearch')), 'أبو');
      await _settle(t);
      expect(_hidden, findsOneWidget);
      expect(find.byKey(const ValueKey('cust_c1')), findsNothing);
    });

    testWidgets('reports: ranked lists (karats / items) replaced, no item names', (t) async {
      await _pumpApp(t, _asDeveloper());
      await _tab(t, 'التقارير');
      expect(_hidden, findsNWidgets(2));
      expect(_nameLeaks(t), isEmpty);
      expect(find.textContaining('عيار 21'), findsNothing);
    });

    testWidgets('settings: expenses, cash close and activity log hidden; staff list stays', (t) async {
      await _pumpApp(t, _asDeveloper());
      await _tab(t, 'الإعدادات');
      for (final (group, rows) in [
        ('tools', ['المصاريف', 'إغلاق الصندوق اليومي']),
        ('team', ['سجل النشاط']),
      ]) {
        await t.tap(find.byKey(ValueKey('groupHeader_$group')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 800));
        for (final r in rows) {
          await t.ensureVisible(find.byKey(ValueKey('row_$r')));
          await t.tap(find.byKey(ValueKey('row_$r')));
          await _settle(t);
          expect(_hidden, findsOneWidget, reason: r);
          expect(_nameLeaks(t), isEmpty, reason: r);
          if (r == 'سجل النشاط') expect(find.text('كل الأشخاص'), findsNothing);
          t.state<NavigatorState>(find.byType(Navigator).last).pop();
          await t.pump(const Duration(milliseconds: 500));
        }
      }
    });

    testWidgets('sale form opens empty; customer picker lists only «— بدون —»; saving is refused', (t) async {
      final f = _asDeveloper();
      await _pumpApp(t, f);
      final before = f.salesT.length;
      await t.ensureVisible(find.text('+ بيع جديد'));
      await t.tap(find.text('+ بيع جديد'));
      await t.pump(const Duration(milliseconds: 500));

      await t.ensureVisible(find.byKey(const ValueKey('customerPicker')));
      await t.tap(find.byKey(const ValueKey('customerPicker')));
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('— بدون —'), findsWidgets);
      expect(find.text('أبو خالد'), findsNothing);
      expect(find.text('أم سامر'), findsNothing);
      expect(find.byKey(const ValueKey('customerAddNew')), findsNothing);
      t.state<NavigatorState>(find.byType(Navigator).last).pop();
      await t.pump(const Duration(milliseconds: 500));

      await t.ensureVisible(find.text('حفظ').first);
      await t.tap(find.text('حفظ').first);
      await t.pump();
      expect(find.text(maskedWriteText), findsOneWidget);
      expect(f.salesT.length, before);
    });

    test('data layer refuses every developer write while hidden; allowed → goes through', () async {
      final f = _asDeveloper();
      final n = f.expensesT.length;
      await expectLater(
        f.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5)),
        throwsA(isA<DataException>().having((e) => e.code, 'code', 'hidden').having((e) => e.messageAr, 'messageAr', maskedWriteText)),
      );
      await expectLater(f.customers.add(Customer.create(name: 'س', phone: '')), throwsA(isA<DataException>()));
      expect(f.expensesT.length, n);
      await f.supportAccess.set(true);
      await f.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5));
      expect(f.expensesT.length, n + 1);
    });
  });

  group('owners and staff', () {
    for (final role in [Role.owner, Role.manager]) {
      testWidgets('${role.key}: lists, names and customers as always', (t) async {
        await _pumpApp(t, FakeBackend(signedInAs: role));
        expect(_hidden, findsNothing);
        expect(find.textContaining('طوق'), findsWidgets);
        await _tab(t, 'الزبائن');
        expect(_hidden, findsNothing);
        expect(find.textContaining('أبو خالد'), findsWidgets);
      });
    }

    test('owner writes are never refused by the privacy switch', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      expect(f.supportAccess.visible, isFalse);
      await f.expenses.add(Expense.create(date: '2026-11-05', category: 'أخرى', amountUsd: 5));
    });
  });

  testWidgets('owner allows «الدعم الفني»: lists come back live; off again: hidden again', (t) async {
    final f = _asDeveloper();
    await _pumpApp(t, f);
    expect(_hidden, findsOneWidget);
    await f.supportAccess.set(true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(_hidden, findsNothing);
    expect(find.textContaining('طوق'), findsWidgets);
    await f.supportAccess.set(false);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(_hidden, findsOneWidget);
    expect(_nameLeaks(t), isEmpty);
  });

  group('developer member row (v1.35 members_select / members_guard_developer)', () {
    FakeBackend withDevRow() {
      final f = FakeBackend(signedInAs: Role.owner);
      f.membersT['mdev'] = const Member(id: 'mdev', email: 'Dev@DarDahab.local', role: Role.owner, userId: 'u-dev');
      return f;
    }

    test('owner / manager never get it; the developer sees his own row', () async {
      final f = withDevRow();
      expect((await f.members.watchMembers().first).map((m) => m.id), isNot(contains('mdev')));
      f.auth.signInAs(Role.manager);
      expect((await f.members.watchMembers().first).map((m) => m.id), isNot(contains('mdev')));
      f.auth.publish(const AuthState(AuthStatus.signedIn, user: AppUser(id: 'u-dev', email: 'dev@dardahab.local', role: Role.owner, isDeveloper: true, memberId: 'mdev')));
      expect((await f.members.watchMembers().first).map((m) => m.id), contains('mdev'));
    });

    test('only the developer may change or remove it', () async {
      final f = withDevRow();
      final row = f.membersT['mdev']!;
      await expectLater(f.members.update(row.copyWith(role: Role.viewer)), throwsA(isA<DataException>()));
      await expectLater(f.members.remove('mdev'), throwsA(isA<DataException>()));
      expect(f.membersT['mdev']!.role, Role.owner);
    });

    testWidgets('owner staff list: no developer row (defensive filter in the page)', (t) async {
      final f = withDevRow();
      await t.binding.setSurfaceSize(const Size(600, 1600));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(ProviderScope(
        overrides: [
          shopConfigProvider.overrideWithValue(_shop),
          dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
          lockStoreProvider.overrideWithValue(InMemoryLockStore()),
          // even if a (stale) cache delivered the row, the page drops it
          membersProvider.overrideWith((ref) => Stream.value(f.membersT.values.toList())),
        ],
        child: MaterialApp(
          theme: buildTheme(_shop.colors),
          locale: const Locale('ar'),
          builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
          home: const Scaffold(body: EmployeesPage()),
        ),
      ));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('member_m1')), findsOneWidget);
      expect(find.byKey(const ValueKey('member_mdev')), findsNothing);
      expect(find.textContaining('Dev@DarDahab.local'), findsNothing);
    });
  });
}
