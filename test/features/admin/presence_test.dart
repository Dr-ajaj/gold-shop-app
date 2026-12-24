import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/admin/admin_presence.dart';
import 'package:gold_shop_app/features/admin/admin_screen.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/settings_screen.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:material_ui/material_ui.dart';

final shop = ShopConfig.fromJson('dar_dahab', (jsonDecode(File('shops/dar_dahab/shop.json').readAsStringSync()) as Map).cast<String, Object?>());

Future<void> pump(WidgetTester t, FakeBackend f, Widget home) async {
  await t.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => t.binding.setSurfaceSize(null));
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        shopConfigProvider.overrideWithValue(shop),
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        lockStoreProvider.overrideWithValue(InMemoryLockStore()),
      ],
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
  final now = DateTime(2026, 11, 5, 12);

  group('formatting', () {
    test('last seen: minutes / hours / days / never', () {
      expect(presenceLastSeenAr(null, now), 'لم يفتح التطبيق بعد');
      expect(presenceLastSeenAr(now.subtract(const Duration(seconds: 20)), now), 'آخر ظهور: قبل أقل من دقيقة');
      expect(presenceLastSeenAr(now.subtract(const Duration(minutes: 7)), now), 'آخر ظهور: قبل 7 دقيقة');
      expect(presenceLastSeenAr(now.subtract(const Duration(minutes: 59)), now), 'آخر ظهور: قبل 59 دقيقة');
      expect(presenceLastSeenAr(now.subtract(const Duration(minutes: 60)), now), 'آخر ظهور: قبل 1 ساعة');
      expect(presenceLastSeenAr(now.subtract(const Duration(hours: 23, minutes: 59)), now), 'آخر ظهور: قبل 23 ساعة');
      expect(presenceLastSeenAr(now.subtract(const Duration(days: 3, hours: 2)), now), 'آخر ظهور: قبل 3 يوم');
    });

    test('platform and version names', () {
      expect(presencePlatformAr('windows'), 'ويندوز');
      expect(presencePlatformAr('android'), 'أندرويد');
      expect(presencePlatformAr('ios'), 'آيفون');
      expect(presencePlatformAr(null), '—');
      expect(presenceVersion(13), '1.2.9');
      expect(presenceVersion(14), '1.3.0');
      expect(presenceVersion(15), 'build 15');
      expect(presenceVersion(null), '—');
    });

    test('online threshold is 6 minutes', () {
      expect(presenceOnlineWindow, const Duration(minutes: 6));
      expect(presenceOnline(null, now), isFalse);
      expect(presenceOnline(now, now), isTrue);
      expect(presenceOnline(now.subtract(const Duration(minutes: 5, seconds: 59)), now), isTrue);
      expect(presenceOnline(now.subtract(const Duration(minutes: 6)), now), isFalse);
      expect(presenceOnline(now.subtract(const Duration(hours: 2)), now), isFalse);
    });

    test('server rows parse (member and pending)', () {
      final m = PresenceEntry.fromJson({
        'email': 'a@x.com', 'role': 'owner', 'shop_name': 'دار دهب', 'last_seen': '2026-11-05T09:00:00Z',
        'build': 14, 'platform': 'windows', 'online': true,
      });
      expect((m.role, m.pending, m.build, m.platform, m.online), (Role.owner, false, 14, 'windows', true));
      expect(m.lastSeen, DateTime.utc(2026, 11, 5, 9));
      final p = PresenceEntry.fromJson({'email': 'p@x.com', 'role': 'pending', 'last_seen': null, 'online': false});
      expect((p.pending, p.lastSeen, p.online), (true, null, false));
    });
  });

  group('fake admin_presence', () {
    test('developer only; members + pending, online first', () async {
      final f = FakeBackend(signedInAs: Role.owner);
      await expectLater(f.admin.presence(), throwsA(isA<DataException>()));
      f.auth.signInAsDeveloper();
      final t0 = f.clock.now();
      f.admin.pending.add(PendingUser(id: 'p1', email: 'new@x.com', createdAt: t0));
      f.admin.lastSeen['samer@dardahab.com'] = (at: t0.subtract(const Duration(minutes: 2)), build: 14, platform: 'android');
      f.admin.lastSeen['new@x.com'] = (at: t0.subtract(const Duration(minutes: 30)), build: 13, platform: 'windows');
      final rows = await f.admin.presence();
      expect(rows.length, f.membersT.length + 1);
      expect(rows.first.email, 'samer@dardahab.com');
      expect(rows.first.online, isTrue);
      final p = rows.firstWhere((r) => r.email == 'new@x.com');
      expect((p.pending, p.online, p.build), (true, false, 13));
      expect(rows.where((r) => r.online).length, 1);
    });
  });

  group('«المتصلين» card', () {
    testWidgets('developer: online dot, last seen, platform + version, refresh', (t) async {
      final f = FakeBackend()..auth.signInAsDeveloper();
      final t0 = f.clock.now();
      f.admin.lastSeen['samer@dardahab.com'] = (at: t0.subtract(const Duration(minutes: 1)), build: 14, platform: 'windows');
      f.admin.pending.add(PendingUser(id: 'p1', email: 'new@x.com', createdAt: t0));
      f.admin.lastSeen['new@x.com'] = (at: t0.subtract(const Duration(hours: 3)), build: 13, platform: 'android');
      await pump(t, f, const AdminScreen());
      await t.tap(find.text('المتصلين'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('presenceCard')), findsOneWidget);
      expect(find.text('متصل الآن'), findsOneWidget);
      expect(find.text('ويندوز · 1.3.0'), findsOneWidget);
      expect(find.text('آخر ظهور: قبل 3 ساعة'), findsOneWidget);
      expect(find.text('أندرويد · 1.2.9'), findsOneWidget);
      expect(find.text('بانتظار الموافقة'), findsOneWidget);
      expect(find.text('1 متصل'), findsOneWidget);
      final calls = f.admin.presenceCalls;
      await t.tap(find.byKey(const ValueKey('presenceRefresh')));
      await t.pumpAndSettle();
      expect(f.admin.presenceCalls, calls + 1);
    });

    testWidgets('auto refresh every 60s while shown, stops when left', (t) async {
      final f = FakeBackend()..auth.signInAsDeveloper();
      await pump(t, f, const AdminScreen());
      await t.tap(find.text('المتصلين'));
      await t.pumpAndSettle();
      final calls = f.admin.presenceCalls;
      await t.pump(const Duration(seconds: 61));
      await t.pumpAndSettle();
      expect(f.admin.presenceCalls, calls + 1);
      await t.tap(find.text('الترخيص'));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 130));
      await t.pumpAndSettle();
      expect(f.admin.presenceCalls, calls + 1);
    });

    for (final role in [Role.owner, Role.manager, Role.sales]) {
      testWidgets('${role.key}: no trace of it', (t) async {
        final f = FakeBackend(signedInAs: role);
        await pump(t, f, const Scaffold(body: SettingsScreen()));
        expect(find.text('المتصلين'), findsNothing);
        expect(find.byType(PresenceCard), findsNothing);
        await expectLater(f.admin.presence(), throwsA(isA<DataException>()));
      });
    }
  });
}
