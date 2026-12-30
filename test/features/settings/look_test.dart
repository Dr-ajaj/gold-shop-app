import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/sync/app_look.dart';
import 'package:gold_shop_app/data/sync/sync_queue.dart' show MemoryStore;

void main() {
  test('the button goes فاتح, غروب, ليلي and back the same way', () async {
    final store = MemoryStore();
    await AppLookChoice.load(store);
    final seen = <AppLook>[];
    for (var i = 0; i < 4; i++) {
      await AppLookChoice.step(AppLookChoice.shown(Brightness.light));
      seen.add(AppLookChoice.look.value);
    }
    expect(seen, [AppLook.dusk, AppLook.night, AppLook.dusk, AppLook.light]);
  });

  test('the choice stays on the device, following the device too', () async {
    final store = MemoryStore();
    await AppLookChoice.load(store);
    await AppLookChoice.choose(AppLook.night);
    await AppLookChoice.load(store);
    expect(AppLookChoice.look.value, AppLook.night);
    await AppLookChoice.setFollowSystem(true, Brightness.light);
    await AppLookChoice.load(store);
    expect(AppLookChoice.shown(Brightness.light), AppLook.light);
    expect(AppLookChoice.shown(Brightness.dark), AppLook.night);
    await AppLookChoice.setFollowSystem(false, Brightness.dark);
    expect(AppLookChoice.look.value, AppLook.night);
  });
}
