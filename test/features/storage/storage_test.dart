/// «مساحة السيرفر» (REFERENCE §21): status levels, rolling cleanup of
/// secondary records only, full reset, the backup ZIP (PDF + Excel + Word)
/// and the settings page / alert strip.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

// ignore: depend_on_referenced_packages
import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xl;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/backup/backup_vault_base.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/storage/backup_data.dart';
import 'package:gold_shop_app/features/storage/backup_files.dart';
import 'package:gold_shop_app/features/storage/storage_banner.dart';
import 'package:gold_shop_app/features/storage/storage_page.dart';
import 'package:material_ui/material_ui.dart';

import '../export/seed.dart';

const _mb = 1024 * 1024;

class _Keep implements FileDelivery {
  _Keep(this.out);
  final List<Uint8List> out;
  @override
  Future<DeliveryResult> deliver({required Uint8List bytes, required String filename, required String mime, String? text, Rect? sharePositionOrigin}) async {
    out.add(bytes);
    return const DeliveryResult(message: 'kept');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('status: server JSON and alert levels', () {
    final s = StorageStatus.fromJson({
      'used_bytes': 30 * _mb, 'limit_bytes': 500 * _mb, 'pct': 6.0, 'db_bytes': 15 * _mb,
      'logs_bytes': 1 * _mb, 'data_bytes': 2 * _mb, 'oldest_log_at': '2026-11-30T04:49:12Z',
    });
    expect(s.level, StorageLevel.ok);
    expect(storageSize(s.usedBytes), '30.0 ميغا');
    expect(StorageStatus(usedBytes: 0, limitBytes: 1, pct: 80).level, StorageLevel.warn);
    expect(StorageStatus(usedBytes: 0, limitBytes: 1, pct: 90).level, StorageLevel.critical);
  });

  test('cleanup keeps sales/customers; reset empties records; staff denied', () async {
    final f = FakeBackend(signedInAs: Role.owner);
    final sales = f.salesT.length, customers = f.customersT.length;
    expect(sales, greaterThan(0));
    await expectLater(f.storage.prune(keepDays: 10), throwsA(isA<DataException>()));
    await f.storage.prune(keepDays: 30);
    expect(f.salesT.length, sales);
    expect(f.customersT.length, customers);
    expect(await f.storage.reset(), greaterThan(0));
    expect(f.salesT, isEmpty);
    expect(f.customersT, isEmpty);
    expect(f.membersT, isNotEmpty); // staff stay

    final staff = FakeBackend(signedInAs: Role.manager);
    await expectLater(staff.storage.status(), throwsA(isA<DataException>()));
    await expectLater(staff.storage.reset(), throwsA(isA<DataException>()));
  });

  testWidgets('backup ZIP holds PDF + Excel + Word with every table', (t) async {
    final f = FakeBackend(signedInAs: Role.owner);
    late WidgetRef r;
    await t.pumpWidget(ProviderScope(
      overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f))],
      child: Consumer(builder: (context, ref, _) {
        r = ref;
        return const SizedBox();
      }),
    ));
    final data = (await t.runAsync(() => collectBackup(r, shopName: 'دار دهب')))!;
    await t.pump();
    expect(data.tables.map((x) => x.title), containsAll(['المبيعات', 'المشتريات', 'الزبائن', 'دفعات الديون', 'المصاريف']));
    expect(data.tables.first.rows.length, f.salesT.length);

    final zip = (await t.runAsync(() => buildBackupZip(data, stem: 'dardahab', assets: testAssets())))!;
    File('/tmp/out_backup.zip').writeAsBytesSync(zip.bytes);
    expect(zip.filename, startsWith('dardahab_backup_'));
    final files = {for (final x in ZipDecoder().decodeBytes(zip.bytes).files) x.name.split('.').last: x.content as List<int>};
    expect(files.keys, containsAll(['pdf', 'xlsx', 'docx']));
    expect(files['pdf']!.sublist(0, 5), '%PDF-'.codeUnits);

    final book = xl.Excel.decodeBytes(files['xlsx']!);
    expect(book.tables.keys, containsAll(['المبيعات', 'الزبائن']));
    expect(book.tables.values.every((s) => s.isRTL), isTrue);

    final docx = ZipDecoder().decodeBytes(files['docx']!);
    final xml = utf8.decode(docx.files.firstWhere((x) => x.name == 'word/document.xml').content as List<int>);
    expect(xml, contains('نسخة احتياطية كاملة'));
    expect(xml, contains('<w:bidi/>'));
    expect(docx.files.map((x) => x.name), containsAll(['[Content_Types].xml', '_rels/.rels']));
  });

  Future<void> pump(WidgetTester t, FakeBackend f, Widget child) async {
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [dataBackendProvider.overrideWithValue(DataBackend.fake(f)), shopConfigProvider.overrideWithValue(testShop())],
      child: Consumer(builder: (context, ref, _) => MaterialApp(
        theme: buildTheme(ref.watch(shopConfigProvider).colors),
        home: Directionality(textDirection: TextDirection.rtl, child: StorageBanner(child: child)),
      )),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('page shows the use; strip appears from 80 %', (t) async {
    final f = FakeBackend(signedInAs: Role.owner);
    await pump(t, f, const StoragePage());
    expect(find.text('6.0%'), findsOneWidget);
    expect(find.byKey(const ValueKey('storageBanner')), findsNothing);

    final g = FakeBackend(signedInAs: Role.owner)..storage.usedBytes = 460 * _mb;
    await pump(t, g, const StoragePage());
    expect(find.text('92.0%'), findsOneWidget);
    expect(find.byKey(const ValueKey('storageBanner')), findsOneWidget);
    expect(find.textContaining('شبه ممتلئة'), findsWidgets);
  });

  testWidgets('«نسخة الآن» hands over one file with all four; it opens with the password', (t) async {
    final f = FakeBackend(signedInAs: Role.owner), out = <Uint8List>[];
    final device = DeviceBackup(vault: MemoryVault(), shopId: 'my_shop', snapshot: () => {'sales': [for (final s in f.salesT.values) s.toJson()]}, iterations: 10);
    late WidgetRef r;
    await t.pumpWidget(ProviderScope(
      overrides: [
        dataBackendProvider.overrideWithValue(DataBackend.fake(f)),
        deviceBackupProvider.overrideWithValue(device),
        fileDeliveryProvider.overrideWithValue(_Keep(out)),
        shopConfigProvider.overrideWithValue(testShop()),
      ],
      child: Consumer(builder: (context, ref, _) {
        r = ref;
        return const SizedBox();
      }),
    ));
    await t.runAsync(() async {
      await downloadFullBackup(r);
      List<String> kinds(Uint8List z) => [for (final x in ZipDecoder().decodeBytes(z).files) x.name.split('.').last];
      expect(kinds(out.single), ['pdf', 'xlsx', 'docx'], reason: 'the daily copy is off');
      await device.enable('right password');
      expect(await downloadFullBackup(r), ('kept', true));
      expect(kinds(out.last), ['pdf', 'xlsx', 'docx', 'gsbackup']);
      expect((await openBackup(restoreFileIn(out.last)!, 'right password')).count('sales'), f.salesT.length);
      expect((await device.status()).lastExport, isNotNull);
    });
  });

  testWidgets('Saudi base: «تصفير كامل» is the developer\'s alone; Dar Dahab keeps it for the owner', (t) async {
    final owner = FakeBackend(signedInAs: Role.owner);
    await pump(t, owner, const StoragePage());
    expect(find.text('تصفير كامل'), findsOneWidget, reason: 'Dar Dahab: unchanged');
    expect(find.byKey(const ValueKey('stReset')), findsOneWidget);

    HomeShop.saudi = true;
    addTearDown(() => HomeShop.saudi = false);
    final saudiOwner = FakeBackend(signedInAs: Role.owner);
    await pump(t, saudiOwner, const StoragePage());
    expect(find.text('تصفير كامل'), findsNothing);
    expect(find.byKey(const ValueKey('stResetCard')), findsNothing);
    expect(find.byKey(const ValueKey('stPrune')), findsOneWidget, reason: 'the cleanup stays for the owner');
    await expectLater(saudiOwner.storage.reset(), throwsA(isA<DataException>()));
    expect(saudiOwner.salesT, isNotEmpty);

    final dev = FakeBackend()..auth.signInAsDeveloper();
    await pump(t, dev, const StoragePage());
    expect(find.text('تصفير كامل'), findsOneWidget);
    expect(find.textContaining('للمطوّر فقط'), findsOneWidget);
    expect(await dev.storage.reset(), greaterThan(0));
    expect(dev.salesT, isEmpty);
  });

  testWidgets('staff never see the strip', (t) async {
    final f = FakeBackend(signedInAs: Role.sales)..storage.usedBytes = 460 * _mb;
    await pump(t, f, const SizedBox());
    expect(find.byKey(const ValueKey('storageBanner')), findsNothing);
  });
}
