import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/supabase/free_version.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel('goldshop/free_version');

  test('days left from the provisioning profile; sidestore renew', () async {
    final exp = DateTime.now().add(const Duration(days: 4, hours: 3));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      return c.method == 'expirationDate' ? exp.millisecondsSinceEpoch : null;
    });
    Uri? opened;
    final s = ProvisionFreeVersionService(isIos: true, open: (u) async {
      opened = u;
      return true;
    });
    final e = await s.expiry();
    expect(e!.daysLeft, 4);
    expect(s.supported, isTrue);
    expect(await s.renew(), isTrue);
    expect(opened.toString(), 'sidestore://');
  });

  test('hidden off iOS and on builds without a profile', () async {
    expect(ProvisionFreeVersionService(isIos: false).supported, isFalse);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async => null);
    final s = ProvisionFreeVersionService(isIos: true);
    expect(await s.expiry(), isNull);
    expect(s.supported, isFalse);
  });
}
