@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/backup/backup_crypto.dart';
import 'package:gold_shop_app/data/backup/backup_vault.dart';
import 'package:gold_shop_app/data/backup/device_backup.dart';

/// Run: flutter test --platform chrome test/data/device_backup_web_test.dart
void main() {
  test('IndexedDB keeps the copy between openings and it opens', () async {
    final id = 'test-${DateTime.now().millisecondsSinceEpoch}';
    final data = {'sales': [{'id': 's1', 'note': 'خاتم'}]};
    final a = DeviceBackup(vault: await openDeviceVault(id), shopId: id, snapshot: () => data, iterations: 1000);
    expect(await a.enable('correct horse'), isTrue);
    final b = DeviceBackup(vault: await openDeviceVault(id), shopId: id, snapshot: () => data, iterations: 1000);
    final copy = (await b.copies()).single;
    expect((await openBackup((await b.read(copy.name))!, 'correct horse')).data, data);
  });
}
