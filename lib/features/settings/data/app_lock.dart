import 'package:gold_core/gold_core.dart' show tr;
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

import 'lock_store.dart';
import 'sha256.dart';

enum BiometricKind { face, fingerprint }

/// Biometric prompt (wrapped so tests do not need the platform plugin).
abstract class BiometricAuth {
  /// Kinds the device has enrolled; empty = none/unsupported.
  Future<Set<BiometricKind>> available();

  /// Shows the system prompt (device passcode is accepted as fallback).
  Future<bool> authenticate(String reasonAr);
}

class LocalAuthBiometric implements BiometricAuth {
  LocalAuthBiometric([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  @override
  Future<Set<BiometricKind>> available() async {
    try {
      if (!await _auth.isDeviceSupported()) return {};
      final types = await _auth.getAvailableBiometrics();
      return {
        if (types.contains(BiometricType.face)) BiometricKind.face,
        if (types.contains(BiometricType.fingerprint) ||
            types.contains(BiometricType.strong) ||
            types.contains(BiometricType.weak))
          BiometricKind.fingerprint,
      };
    } catch (_) {
      return {};
    }
  }

  @override
  Future<bool> authenticate(String reasonAr) async {
    try {
      return await _auth.authenticate(localizedReason: reasonAr);
    } catch (_) {
      return false;
    }
  }
}

/// App lock: Face ID / fingerprint and/or a 4-digit PIN; relocks when the app
/// comes back from the background after [relockAfter].
class AppLockController extends ChangeNotifier {
  AppLockController({
    required this._store,
    required BiometricAuth biometric,
    this.relockAfter = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _bio = biometric,
       _clock = clock ?? DateTime.now;

  final LockStore _store;
  final BiometricAuth _bio;
  final Duration relockAfter;
  final DateTime Function() _clock;

  LockConfig _config = const LockConfig();
  bool _locked = false;
  bool _ready = false;
  bool _busy = false;
  DateTime? _pausedAt;
  Set<BiometricKind> _available = {};

  LockConfig get config => _config;
  bool get locked => _locked;
  bool get ready => _ready;

  /// Kinds the device offers (for showing the right rows).
  Set<BiometricKind> get available => _available;

  /// Loads the saved config; locks straight away on a cold start when a lock is on.
  Future<void> init() async {
    _config = await _store.loadConfig();
    _available = await _bio.available();
    final hash = await _store.loadPinHash();
    final m = await _store.loadMisses();
    _misses = m.misses;
    _pinUntil = m.until;
    if (_config.pin && hash == null) _config = _config.copyWith(pin: false); // never lock without a PIN
    _locked = _config.any;
    _ready = true;
    notifyListeners();
  }

  Future<void> _save(LockConfig c) async {
    _config = c;
    await _store.saveConfig(c);
    notifyListeners();
  }

  /// Turns Face ID / fingerprint on after the user proves it works.
  Future<bool> setBiometric(BiometricKind kind, bool on) async {
    if (on) {
      _busy = true;
      final ok = await _bio.authenticate(tr('تأكيد تفعيل القفل بالبصمة'));
      _busy = false;
      if (!ok) return false;
    }
    await _save(kind == BiometricKind.face ? _config.copyWith(face: on) : _config.copyWith(finger: on));
    return true;
  }

  static String _hash(String salt, String pin) => '$salt:${sha256Hex('$salt|$pin')}';

  /// Sets (or changes) the 4-digit PIN and turns the PIN lock on.
  Future<void> setPin(String pin) async {
    assert(RegExp(r'^\d{4}$').hasMatch(pin));
    final r = Random.secure();
    final salt = List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
    await _store.savePinHash(_hash(salt, pin));
    await _save(_config.copyWith(pin: true));
  }

  Future<void> disablePin() async {
    await _store.savePinHash(null);
    await _save(_config.copyWith(pin: false));
  }

  Future<bool> checkPin(String pin) async {
    final stored = await _store.loadPinHash();
    if (stored == null) return false;
    final salt = stored.split(':').first;
    return _hash(salt, pin) == stored;
  }

  /// Wrong tries allowed before waiting; then 30 s, doubled each time up to 15 minutes.
  static const pinTries = 5;
  static Duration pinWait(int misses) {
    if (misses < pinTries) return Duration.zero;
    final s = 30 * (1 << (misses - pinTries).clamp(0, 5));
    return Duration(seconds: s > 900 ? 900 : s);
  }

  /// How long the PIN still waits (zero = it may be tried).
  Duration get pinWaitLeft {
    final left = _pinUntil?.difference(_clock()) ?? Duration.zero;
    if (left.isNegative) return Duration.zero;
    // A clock moved back must not wait longer than the rule says.
    return left > pinWait(_misses) ? pinWait(_misses) : left;
  }

  int _misses = 0;
  DateTime? _pinUntil;

  /// Unlocks when the PIN matches.
  Future<bool> unlockWithPin(String pin) async {
    if (pinWaitLeft > Duration.zero) return false;
    if (!await checkPin(pin)) {
      _misses++;
      final wait = pinWait(_misses);
      _pinUntil = wait == Duration.zero ? null : _clock().add(wait);
      await _store.saveMisses(_misses, _pinUntil);
      return false;
    }
    _misses = 0;
    _pinUntil = null;
    await _store.saveMisses(0, null);
    _unlock();
    return true;
  }

  /// Unlocks through the system biometric prompt.
  Future<bool> unlockWithBiometric() async {
    if (!_config.biometric) return false;
    _busy = true;
    final ok = await _bio.authenticate(tr('افتح التطبيق'));
    _busy = false;
    if (ok) _unlock();
    return ok;
  }

  void _unlock() {
    _locked = false;
    notifyListeners();
  }

  /// Locks immediately (also used by "جرّب شاشة القفل الآن").
  void lockNow() {
    if (!_config.any) return;
    _locked = true;
    notifyListeners();
  }

  /// Feed from `WidgetsBindingObserver.didChangeAppLifecycleState`.
  void onLifecycle(AppLifecycleState state) {
    if (_busy) return; // the system prompt itself pauses the app
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _pausedAt ??= _clock();
      case AppLifecycleState.resumed:
        final p = _pausedAt;
        _pausedAt = null;
        if (p != null && _config.any && _clock().difference(p) >= relockAfter) lockNow();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }
}
