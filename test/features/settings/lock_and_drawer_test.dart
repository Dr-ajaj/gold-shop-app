import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/data/app_lock.dart';
import 'package:gold_shop_app/features/settings/data/app_updater.dart';
import 'package:gold_shop_app/features/settings/data/lock_store.dart';
import 'package:gold_shop_app/features/settings/domain/cash_logic.dart';

class _NoBio implements BiometricAuth {
  @override
  dynamic noSuchMethod(Invocation i) => i.memberName == #available ? Future.value(<BiometricKind>{}) : Future.value(false);
}

void main() {
  test('five wrong PINs wait, longer each time, also after a restart', () async {
    var now = DateTime(2026, 12, 25, 12);
    final store = InMemoryLockStore();
    AppLockController make() => AppLockController(store: store, biometric: _NoBio(), clock: () => now);
    var c = make();
    await c.init();
    await c.setPin('1234');
    c.lockNow();
    for (var i = 0; i < 4; i++) {
      expect(await c.unlockWithPin('0000'), isFalse);
    }
    expect(c.pinWaitLeft, Duration.zero);
    await c.unlockWithPin('0000');
    expect(c.pinWaitLeft, const Duration(seconds: 30));
    expect(await c.unlockWithPin('1234'), isFalse, reason: 'waiting');

    c = make();
    await c.init();
    expect(c.pinWaitLeft, const Duration(seconds: 30));
    now = now.add(const Duration(seconds: 31));
    await c.unlockWithPin('0000');
    expect(c.pinWaitLeft, const Duration(seconds: 60));
    now = now.add(const Duration(seconds: 61));
    expect(await c.unlockWithPin('1234'), isTrue);
    c.lockNow();
    await c.unlockWithPin('0000');
    expect(c.pinWaitLeft, Duration.zero, reason: 'the count starts again');
  });

  test('money out leaves the drawer it was paid from', () {
    final e = Expense(id: 'e', date: '2026-12-25', category: 'x', amountUsd: 50);
    final lira = Expense(id: 'f', date: '2026-12-25', category: 'x', amountUsd: 20, paidBy: const PaidBy(PayMethod.cash, Currency.syp, 115));
    final out = expectedByBucket(const [], const [], (purchases: const [], scrap: const [], expenses: [e, lira]));
    expect(out[bucketKeyOf(PayMethod.cash, Currency.usd)], -50);
    expect(out[bucketKeyOf(PayMethod.cash, Currency.syp)], -2300);
  });

  test('an update file that does not match is deleted', () async {
    final dir = Directory.systemTemp.createTempSync('upd');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/a.apk')..writeAsStringSync('abc');
    await verifyDownload(f, 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD');
    expect(f.existsSync(), isTrue);
    await expectLater(verifyDownload(f, '00'), throwsA(isA<UpdateDownloadException>()));
    expect(f.existsSync(), isFalse);
  });
}
