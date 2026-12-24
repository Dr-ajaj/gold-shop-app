import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/backup/backup_vault_base.dart';
import 'package:gold_shop_app/data/backup/device_backup.dart';

class _BrokenVault extends MemoryVault {
  bool broken = false;
  @override
  Future<void> write(String name, String value) async => super.write(name, broken && name.startsWith('copy_') ? value.substring(1) : value);
}

void main() {
  var clock = DateTime(2026, 12, 1, 10);
  Map<String, Object?>? data = {'sales': [{'id': 's1', 'note': 'خاتم'}], 'customers': []};
  DeviceBackup make(BackupVault v) => DeviceBackup(vault: v, shopId: 'shop', snapshot: () => data, now: () => clock, iterations: 10);

  setUp(() {
    clock = DateTime(2026, 12, 1, 10);
    data = {'sales': [{'id': 's1', 'note': 'خاتم'}], 'customers': []};
  });

  test('round trip with the recovery password; nothing readable in the file', () async {
    final v = MemoryVault();
    final b = make(v);
    expect(await b.enable('correct horse'), isTrue);
    final copy = (await b.copies()).single;
    final file = (await b.read(copy.name))!;
    expect(file, isNot(contains('خاتم')));
    expect(v.data.values.join(), isNot(contains('correct horse')));
    final o = await openBackup(file, 'correct horse');
    expect(o.data, data);
    expect(o.count('sales'), 1);
    expect(o.shop, 'shop');
  });

  test('wrong password, altered file and foreign file are refused', () async {
    final b = make(MemoryVault());
    await b.enable('correct horse');
    final file = (await b.read((await b.copies()).single.name))!;
    Future<BackupError> fail(String f, String p) async {
      try {
        await openBackup(f, p);
      } on BackupException catch (e) {
        return e.error;
      }
      fail_('opened');
    }

    expect(await fail(file, 'wrong'), BackupError.wrongPassword);
    final j = jsonDecode(file) as Map<String, dynamic>;
    j['shop'] = 'other';
    expect(await fail(jsonEncode(j), 'correct horse'), BackupError.damaged);
    expect(await fail('hello', 'x'), BackupError.notABackup);
  });

  test('one copy a day, last seven days, not rewritten too often', () async {
    final b = make(MemoryVault());
    await b.enable('pw-123456');
    clock = clock.add(const Duration(minutes: 5));
    expect(await b.run(), isFalse);
    clock = clock.add(const Duration(hours: 1));
    expect(await b.run(), isTrue);
    expect(await b.copies(), hasLength(1));
    for (var i = 0; i < 9; i++) {
      clock = clock.add(const Duration(days: 1));
      expect(await b.run(), isTrue);
    }
    final c = await b.copies();
    expect(c, hasLength(7));
    expect(c.first.at.day, 10);
    expect(c.last.at.day, 4);
  });

  test('a bad write keeps the old copy; unloaded data writes nothing', () async {
    final v = _BrokenVault();
    final b = make(v);
    await b.enable('pw-123456');
    final first = (await b.copies()).single.name;
    v.broken = true;
    clock = clock.add(const Duration(days: 1));
    expect(await b.run(), isFalse);
    expect((await b.copies()).single.name, first);
    v.broken = false;
    data = null;
    expect(await b.run(), isFalse);
    expect((await b.copies()).single.name, first);
  });

  test('the developer key opens the copy, another key does not', () async {
    final mine = await newDeveloperKey(), other = await newDeveloperKey();
    final b = DeviceBackup(vault: MemoryVault(), shopId: 'shop', snapshot: () => data, now: () => clock, iterations: 10, developerKey: mine.publicKey);
    await b.enable('pw-123456');
    final file = (await b.read((await b.copies()).single.name))!;
    expect((await openBackupAsDeveloper(file, mine.privateFile)).data, data);
    await expectLater(openBackupAsDeveloper(file, other.privateFile), throwsA(isA<BackupException>()));
    expect(file, isNot(contains((jsonDecode(mine.privateFile) as Map)['private'])));
  });

  test('off until a password is set', () async {
    final b = make(MemoryVault());
    expect(await b.run(), isFalse);
    expect((await b.status()).enabled, isFalse);
  });

  test('weekly reminder to save a copy outside the app', () async {
    final b = make(MemoryVault());
    await b.enable('pw-123456');
    expect((await b.status()).exportDue(clock), isTrue);
    await b.markExported();
    expect((await b.status()).exportDue(clock), isFalse);
    expect((await b.status()).exportDue(clock.add(const Duration(days: 8))), isTrue);
  });
}

Never fail_(String m) => throw TestFailure(m);
