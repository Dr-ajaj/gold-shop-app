import 'dart:js_interop';

import 'app_lock.dart';
import 'lock_store.dart';

@JS('shopPasskey.kind')
external JSPromise<JSString> _kind();
@JS('shopPasskey.auth')
external JSPromise<JSBoolean> _auth(String appName);
@JS('shopPasskey.get')
external String _get(String k);
@JS('shopPasskey.set')
external void _set(String k, String v);

/// Face ID / fingerprint on the web through a local passkey (web/passkey.js).
class WebPasskeyBiometric implements BiometricAuth {
  @override
  Future<Set<BiometricKind>> available() async {
    try {
      final k = (await _kind().toDart).toDart;
      if (k == 'face') return {BiometricKind.face};
      if (k == 'finger') return {BiometricKind.fingerprint};
    } catch (_) {}
    return {};
  }

  @override
  Future<bool> authenticate(String reasonAr) async {
    try {
      return (await _auth('').toDart).toDart;
    } catch (_) {
      return false;
    }
  }
}

/// Lock settings in this browser's localStorage (stays on this device only).
class WebLockStore implements LockStore {
  String _g(String k) {
    try {
      return _get(k);
    } catch (_) {
      return '';
    }
  }

  void _s(String k, String v) {
    try {
      _set(k, v);
    } catch (_) {}
  }

  @override
  Future<LockConfig> loadConfig() async =>
      LockConfig(face: _g('face') == '1', finger: _g('finger') == '1', pin: _g('pin') == '1');

  @override
  Future<void> saveConfig(LockConfig c) async {
    _s('face', c.face ? '1' : '');
    _s('finger', c.finger ? '1' : '');
    _s('pin', c.pin ? '1' : '');
  }

  @override
  Future<String?> loadPinHash() async {
    final h = _g('pinHash');
    return h.isEmpty ? null : h;
  }

  @override
  Future<void> savePinHash(String? hash) async => _s('pinHash', hash ?? '');

  @override
  Future<({int misses, DateTime? until})> loadMisses() async => missesOf(_g('misses'));

  @override
  Future<void> saveMisses(int misses, DateTime? until) async => _s('misses', missesText(misses, until));
}
