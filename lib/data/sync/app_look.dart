import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'sync_queue.dart';

/// «الشكل» of this device.
enum AppLook {
  light('فاتح'),
  dusk('غروب'),
  night('ليلي');

  const AppLook(this.labelAr);
  final String labelAr;
}

/// «الشكل»: every phone chooses on its own (not sent to the server, stays
/// after signing out). Either one of the three looks, or following the
/// device's own light / dark setting.
abstract final class AppLookChoice {
  static const key = 'app_look';
  static const systemValue = 'system';
  static KeyValueStore _store = MemoryStore();

  static final look = ValueNotifier<AppLook>(AppLook.light);
  static final followSystem = ValueNotifier<bool>(false);

  /// From «غروب» the button goes on the way it was going: true → «ليلي».
  static bool towardsNight = true;

  static Future<void> load(KeyValueStore store) async {
    _store = store;
    final v = await store.read(key);
    followSystem.value = v == systemValue;
    look.value = AppLook.values.asNameMap()[v] ?? AppLook.light;
    towardsNight = true;
  }

  /// The look on screen for a device in [platform] brightness.
  static AppLook shown(Brightness platform) {
    if (!followSystem.value) return look.value;
    return platform == Brightness.dark ? AppLook.night : AppLook.light;
  }

  static Future<void> choose(AppLook next) {
    followSystem.value = false;
    look.value = next;
    return _store.write(key, next.name);
  }

  /// One press of the button: فاتح ← غروب ← ليلي ← غروب ← فاتح.
  static Future<void> step(AppLook from) {
    if (from == AppLook.light) towardsNight = true;
    if (from == AppLook.night) towardsNight = false;
    final next = AppLook.values[from.index + (towardsNight ? 1 : -1)];
    return choose(next);
  }

  static Future<void> setFollowSystem(bool on, Brightness platform) {
    if (on) {
      followSystem.value = true;
      return _store.write(key, systemValue);
    }
    return choose(shown(platform));
  }
}

/// The look shown now.
final appLookProvider = Provider<AppLook>((ref) {
  void changed() => ref.invalidateSelf();
  AppLookChoice.look.addListener(changed);
  AppLookChoice.followSystem.addListener(changed);
  ref.onDispose(() {
    AppLookChoice.look.removeListener(changed);
    AppLookChoice.followSystem.removeListener(changed);
  });
  return AppLookChoice.shown(SchedulerBinding.instance.platformDispatcher.platformBrightness);
});
