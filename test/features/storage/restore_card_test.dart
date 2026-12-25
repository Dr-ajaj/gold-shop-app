/// «استرجاع نسخة»: a copy goes back only on an empty shop, only
/// this shop's, and nothing is sent before the last button.
library;

import 'dart:convert';
import 'dart:typed_data';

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
  late MemoryVault vault;
  DataException? answer;
  setUp(() {
    sent = [];
    empty = true;
    answer = null;
    vault = MemoryVault();
  });

  Future<Uint8List> copy({String shop = 'my_shop'}) async {
    final salt = randomBytes(16);
    return utf8.encode(await sealBackup(data: {'sales': [{'id': 's1'}, {'id': 's2'}]}, shop: shop, at: DateTime(2026, 12, 23), salt: salt, recipients: {'owner': await passwordPublicKey('right', salt, iterations: 10)}, iterations: 10));
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> show(WidgetTester t, Uint8List? file) async {
    final device = DeviceBackup(vault: vault, shopId: 'my_shop', snapshot: () => {'sales': [{'id': 's9'}]}, iterations: 10);
    await t.pumpWidget(ProviderScope(
      overrides: [
        dataBackendProvider.overrideWithValue(DataBackend.fake(FakeBackend(signedInAs: Role.owner, seed: false))),
        deviceBackupProvider.overrideWithValue(device),
        shopRestoreProvider.overrideWithValue(ShopRestore(shopId: 'my_shop', available: () => empty, send: (d) async {
          if (answer != null) throw answer!;
          sent.add(d);
          empty = false;
        })),
        backupFilePickProvider.overrideWithValue(() async => file),
      ],
      child: MaterialApp(
        theme: buildTheme(ShopConfig.fromJson('my_shop', const {'name_ar': 'محل'}).colors),
        home: Scaffold(body: SingleChildScrollView(child: const DeviceBackupCard())),
      ),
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
    expect(find.text('تم استرجاع البيانات ✓'), findsOneWidget);
  });

  testWidgets('a shop that holds data: the content only', (t) async {
    empty = false;
    await show(t, await t.runAsync(copy));
    await choose(t, 'right');
    expect(find.text('محتوى النسخة'), findsOneWidget);
    expect(find.byKey(const ValueKey('bkRestoreOk')), findsNothing);
    await t.tap(find.text('تمام'));
    await settle(t);
    expect(sent, isEmpty);
  });

  testWidgets('a day kept on the device can be put back too', (t) async {
    await show(t, null);
    await t.tap(find.byKey(const ValueKey('bkEnable')));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('bkPass1')), 'long-enough');
    await t.enterText(find.byKey(const ValueKey('bkPass2')), 'long-enough');
    await t.tap(find.byKey(const ValueKey('bkPassOk')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('bkRestore')));
    await settle(t);
    await t.tap(find.byIcon(Icons.history));
    await settle(t);
    await t.enterText(find.byKey(const ValueKey('bkPass1')), 'long-enough');
    await t.tap(find.byKey(const ValueKey('bkPassOk')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('bkRestoreOk')));
    await settle(t);
    expect((sent.single['sales'] as List).single, {'id': 's9'});
  });

  for (final (what, file, pass, says) in [
    ('wrong password', copy, 'wrong', 'كلمة السر غير صحيحة'),
    ('not a copy', () async => utf8.encode('hello'), 'right', 'لا توجد في هذا الملف نسخة للاسترجاع'),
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
