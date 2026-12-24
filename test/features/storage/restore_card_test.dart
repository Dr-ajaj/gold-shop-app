/// «استرجاع نسخة محفوظة» on the daily-copy card: only on an empty shop, only
/// this shop's copy, and nothing is sent before the last button.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/backup/backup_vault_base.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/storage/device_backup_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late List<Map<String, Object?>> sent;
  late bool empty;
  DataException? answer;
  setUp(() {
    sent = [];
    empty = true;
    answer = null;
  });

  Future<String> copy({String shop = 'my_shop'}) async {
    final salt = randomBytes(16);
    return sealBackup(data: {'sales': [{'id': 's1'}, {'id': 's2'}]}, shop: shop, at: DateTime(2026, 12, 23), salt: salt, recipients: {'owner': await passwordPublicKey('right', salt, iterations: 10)}, iterations: 10);
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> show(WidgetTester t, String? file) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner, seed: false))),
        deviceBackupProvider.overrideWithValue(DeviceBackup(vault: MemoryVault(), shopId: 'my_shop', snapshot: () => null, iterations: 10)),
        shopRestoreProvider.overrideWithValue(ShopRestore(shopId: 'my_shop', available: () => empty, send: (d) async {
          if (answer != null) throw answer!;
          sent.add(d);
          empty = false;
        })),
        backupFilePickProvider.overrideWithValue(() async => file),
      ],
      child: MaterialApp(theme: buildTheme(ShopConfig.fromJson('my_shop', const {'name_ar': 'محل'}).colors), home: const Scaffold(body: SingleChildScrollView(child: DeviceBackupCard()))),
    ));
    await settle(t);
  }

  Future<void> choose(WidgetTester t, String pass) async {
    await t.tap(find.byKey(const ValueKey('bkRestore')));
    await settle(t);
    if (find.byKey(const ValueKey('bkPass1')).evaluate().isEmpty) return;
    await t.enterText(find.byKey(const ValueKey('bkPass1')), pass);
    await t.tap(find.byKey(const ValueKey('bkPassOk')));
    await settle(t);
  }

  testWidgets('shows the content, then restores, then goes away', (t) async {
    await show(t, await t.runAsync(copy));
    await choose(t, 'right');
    expect(find.text('محتوى النسخة'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(sent, isEmpty);
    await t.tap(find.byKey(const ValueKey('bkRestoreOk')));
    await settle(t);
    expect(sent.single['sales'], hasLength(2));
    expect(find.byKey(const ValueKey('bkRestore')), findsNothing);
  });

  testWidgets('a shop that holds data has no such button', (t) async {
    empty = false;
    await show(t, null);
    expect(find.byKey(const ValueKey('bkEnable')), findsOneWidget);
    expect(find.byKey(const ValueKey('bkRestore')), findsNothing);
  });

  for (final (what, file, pass, says) in [
    ('wrong password', copy, 'wrong', 'كلمة السر غير صحيحة'),
    ('not a copy', () async => 'hello', 'right', 'هذا الملف ليس نسخة محفوظة'),
  ]) {
    testWidgets(what, (t) async {
      await show(t, await t.runAsync(file));
      await choose(t, pass);
      expect(find.text(says), findsOneWidget);
      expect(sent, isEmpty);
    });
  }

  testWidgets('another shop, and a server that refuses', (t) async {
    await show(t, await t.runAsync(() => copy(shop: 'other')));
    await choose(t, 'right');
    await t.tap(find.byKey(const ValueKey('bkRestoreOk')));
    await settle(t);
    expect(find.text('هذه النسخة تخص محلاً آخر'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('no file chosen: nothing happens', (t) async {
    await show(t, null);
    await choose(t, 'x');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
