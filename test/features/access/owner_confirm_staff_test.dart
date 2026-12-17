import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/pages/employees_page.dart';
import 'package:material_ui/material_ui.dart';

/// v151 «حسابات غير مؤكدة» in the owner's الموظفين page (switch `staff_confirm`).
final _shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());
final _now = DateTime.utc(2026, 12, 17, 9);

Map<String, Object?> _answer({bool open = true, int? limit}) => {
  'shop_id': 's1',
  'open': [if (open) Features.staffConfirm],
  'known': [Features.staffConfirm],
  if (limit != null) 'staff': {'limit': limit, 'used': 2},
  'server_time': '2026-12-17T09:00:00Z',
};

FakeBackend _shopWithUnconfirmed() {
  final b = FakeBackend(signedInAs: Role.owner);
  b.admin.unconfirmed.addAll([
    UnconfirmedUser(id: 'u-new', email: 'new@x.com', createdAt: DateTime.utc(2026, 12, 16)),
    UnconfirmedUser(id: 'u-other', email: 'other@x.com', createdAt: DateTime.utc(2026, 12, 15), memberShopId: 'another-shop'),
  ]);
  return b;
}

Future<void> _pump(WidgetTester t, FakeBackend b) async {
  await t.binding.setSurfaceSize(const Size(500, 1800));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(_shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(b)),
      ],
      child: MaterialApp(
        theme: buildTheme(_shop.colors),
        locale: const Locale('ar'),
        builder: (c, w) => Directionality(textDirection: TextDirection.rtl, child: w!),
        home: const Scaffold(body: EmployeesPage()),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test('UnconfirmedStaff.fromJson', () {
    final u = UnconfirmedStaff.fromJson({'user_id': 'a', 'email': 'a@x.com', 'created_at': '2026-12-16T10:00:00Z', 'member_id': 'm9', 'member_role': 'manager'});
    expect(u.added, isTrue);
    expect(u.memberRole, Role.manager);
    expect(UnconfirmedStaff.fromJson({'user_id': 'b', 'email': 'b@x.com'}).added, isFalse);
  });

  test('fake repo: owner role refused; other shop hidden; confirm adds the member', () async {
    final b = _shopWithUnconfirmed();
    expect((await b.invites.unconfirmed()).map((u) => u.email), ['new@x.com']);
    await expectLater(b.invites.confirmAccount('u-new', Role.owner), throwsA(isA<DataException>()));
    await b.invites.confirmAccount('u-new', Role.viewer, accessUntil: '2027-01-31');
    final m = b.membersT.values.singleWhere((m) => m.email == 'new@x.com');
    expect((m.role, m.userId, m.accessUntil), (Role.viewer, 'u-new', '2027-01-31'));
    expect(await b.invites.unconfirmed(), isEmpty);
    await expectLater(b.invites.confirmAccount('u-new', Role.sales), throwsA(isA<DataException>()));
  });

  testWidgets('switch closed (older server) → no card', (t) async {
    final b = _shopWithUnconfirmed();
    await _pump(t, b);
    expect(find.byKey(const ValueKey('unconfirmedStaff')), findsNothing);
  });

  testWidgets('switch open → card; confirm with a role, no owner choice', (t) async {
    final b = _shopWithUnconfirmed();
    await b.features.apply(_answer(), now: _now);
    await _pump(t, b);
    expect(find.text('حسابات غير مؤكدة'), findsOneWidget);
    expect(find.text('new@x.com'), findsOneWidget);
    expect(find.text('other@x.com'), findsNothing);

    await t.tap(find.byKey(const ValueKey('ucOk_u-new')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ucWarn')), findsOneWidget);
    final select = t.widget<RoleSelect>(find.byKey(const ValueKey('ucRole')));
    expect(select.roles, isNot(contains(Role.owner)));
    await t.tap(find.byKey(const ValueKey('ucSave')));
    await t.pumpAndSettle();
    expect(b.membersT.values.singleWhere((m) => m.email == 'new@x.com').role, Role.sales);
    expect(find.byKey(const ValueKey('ucEmpty')), findsOneWidget);
  });

  testWidgets('a staff member (not owner) sees no card', (t) async {
    final b = FakeBackend(signedInAs: Role.sales);
    await b.features.apply(_answer(), now: _now);
    await _pump(t, b);
    expect(find.byKey(const ValueKey('unconfirmedStaff')), findsNothing);
  });
}
