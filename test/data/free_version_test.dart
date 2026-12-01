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
    // Runs the one-time SideStore «Refresh All Apps» shortcut, back to the app after.
    expect(opened!.scheme, 'shortcuts');
    expect(opened!.host, 'x-callback-url');
    expect(opened!.path, '/run-shortcut');
    expect(opened!.queryParameters['name'], kRenewShortcutName);
    expect(opened!.queryParameters['x-success'], 'app.goldshop://free-renewed');
    expect(opened!.queryParameters['x-error'], 'sidestore://');
  });

  test('renew falls back to sidestore:// when Shortcuts cannot open', () async {
    final tried = <String>[];
    final s = ProvisionFreeVersionService(isIos: true, open: (u) async {
      tried.add(u.scheme);
      return u.scheme == 'sidestore';
    });
    expect(await s.renew(), isTrue);
    expect(tried, ['shortcuts', 'sidestore']);
  });

  test('hidden off iOS and on builds without a profile', () async {
    expect(ProvisionFreeVersionService(isIos: false).supported, isFalse);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async => null);
    final s = ProvisionFreeVersionService(isIos: true);
    expect(await s.expiry(), isNull);
    expect(s.supported, isFalse);
  });
}
