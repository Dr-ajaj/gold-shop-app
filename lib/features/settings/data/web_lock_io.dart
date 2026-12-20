import 'app_lock.dart';
import 'lock_store.dart';

/// Native builds never use these (see settings_providers.dart); stubs only.
class WebPasskeyBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async => {};
  @override
  Future<bool> authenticate(String reasonAr) async => false;
}

class WebLockStore extends InMemoryLockStore {}
