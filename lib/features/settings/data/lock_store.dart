import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

@immutable
class LockConfig {
  const LockConfig({this.face = false, this.finger = false, this.pin = false});
  final bool face;
  final bool finger;
  final bool pin;

  bool get biometric => face || finger;
  bool get any => face || finger || pin;

  LockConfig copyWith({bool? face, bool? finger, bool? pin}) =>
      LockConfig(face: face ?? this.face, finger: finger ?? this.finger, pin: pin ?? this.pin);
}

/// Where the app lock settings and the salted PIN hash live on this device.
abstract class LockStore {
  Future<LockConfig> loadConfig();
  Future<void> saveConfig(LockConfig config);
  Future<String?> loadPinHash();
  Future<void> savePinHash(String? hash);
}

/// Per-device JSON file in the app support directory (never synced to the cloud).
class FileLockStore implements LockStore {
  FileLockStore({Future<File> Function()? file}) : _file = file ?? _defaultFile;
  final Future<File> Function() _file;

  static Future<File> _defaultFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}app_lock.json');
  }

  Future<Map<String, Object?>> _read() async {
    try {
      final f = await _file();
      if (!await f.exists()) return {};
      return (jsonDecode(await f.readAsString()) as Map).cast<String, Object?>();
    } on Object {
      return {};
    }
  }

  Future<void> _write(Map<String, Object?> m) async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(m), flush: true);
    } on Object {
      // Storage problems must never lock the owner out; the lock just stays off.
    }
  }

  @override
  Future<LockConfig> loadConfig() async {
    final m = await _read();
    return LockConfig(face: m['face'] == true, finger: m['finger'] == true, pin: m['pin'] == true);
  }

  @override
  Future<void> saveConfig(LockConfig c) async {
    final m = await _read();
    m
      ..['face'] = c.face
      ..['finger'] = c.finger
      ..['pin'] = c.pin;
    await _write(m);
  }

  @override
  Future<String?> loadPinHash() async => (await _read())['pinHash'] as String?;

  @override
  Future<void> savePinHash(String? hash) async {
    final m = await _read();
    if (hash == null) {
      m.remove('pinHash');
    } else {
      m['pinHash'] = hash;
    }
    await _write(m);
  }
}

/// In-memory store (tests).
class InMemoryLockStore implements LockStore {
  LockConfig _cfg = const LockConfig();
  String? _hash;
  @override
  Future<LockConfig> loadConfig() async => _cfg;
  @override
  Future<void> saveConfig(LockConfig config) async => _cfg = config;
  @override
  Future<String?> loadPinHash() async => _hash;
  @override
  Future<void> savePinHash(String? hash) async => _hash = hash;
}
