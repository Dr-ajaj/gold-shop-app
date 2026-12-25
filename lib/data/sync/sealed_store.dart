/// The shop's data on this device, encrypted (AES-GCM). The key is kept by the
/// system: Android Keystore, Windows account (DPAPI). A copy of the files is
/// unreadable on another device or under another Windows account.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'sync_queue.dart';

/// Protects the data key with something only this device (account) holds.
abstract interface class KeyGuard {
  Future<List<int>> wrap(List<int> key);
  Future<List<int>> unwrap(List<int> wrapped);
}

const _mark = 'SEALED1:';

String _join(SecretBox b) => _mark + base64Encode(b.concatenation());

Future<String> _seal(List<int> key, String text) async =>
    _join(await AesGcm.with256bits().encrypt(utf8.encode(text), secretKey: SecretKey(key)));

Future<String> _open(List<int> key, String sealed) async {
  final box = SecretBox.fromConcatenation(base64Decode(sealed.substring(_mark.length)), nonceLength: 12, macLength: 16);
  return utf8.decode(await AesGcm.with256bits().decrypt(box, secretKey: SecretKey(key)));
}

/// Big texts away from the screen's thread.
Future<String> _run(Future<String> Function(List<int>, String) f, List<int> key, String text) =>
    text.length < 20000 ? f(key, text) : Isolate.run(() => f(key, text));

class SealedStore implements KeyValueStore {
  SealedStore._(this._files, this._key);
  final FileStore _files;
  final List<int> _key;

  /// Opens [dir]: makes the key on first use and encrypts what earlier builds
  /// left readable. Without a working system key store the files stay as they
  /// were ([FileStore]); nothing is ever lost for the sake of encryption.
  static Future<KeyValueStore> open(Directory dir, KeyGuard guard) async {
    final files = FileStore(dir);
    final keyFile = File('${dir.path}/device.key');
    List<int>? key;
    for (var i = 0; key == null && i < 3 && keyFile.existsSync(); i++) {
      try {
        key = await guard.unwrap(base64Decode(await keyFile.readAsString()));
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    if (key == null) {
      final r = Random.secure();
      final fresh = [for (var i = 0; i < 32; i++) r.nextInt(256)];
      try {
        final wrapped = await guard.wrap(fresh);
        final back = await guard.unwrap(wrapped);
        if (base64Encode(back) != base64Encode(fresh)) return files;
        await dir.create(recursive: true);
        // The old key is gone for good: its files are put aside, not deleted.
        if (keyFile.existsSync()) await _putAside(dir);
        final tmp = File('${keyFile.path}.tmp');
        await tmp.writeAsString(base64Encode(wrapped), flush: true);
        await tmp.rename(keyFile.path);
        key = fresh;
      } catch (_) {
        if (keyFile.existsSync()) await _putAside(dir);
        return files;
      }
    }
    final store = SealedStore._(files, key);
    for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      final text = await f.readAsString();
      if (text.startsWith(_mark)) continue;
      final name = f.uri.pathSegments.last;
      await store.write(name.substring(0, name.length - 5), text);
    }
    return store;
  }

  static Future<void> _putAside(Directory dir) async {
    final at = DateTime.now().millisecondsSinceEpoch;
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.endsWith('.key') || (f.path.endsWith('.json') && f.readAsStringSync().startsWith(_mark))) {
        await f.rename('${f.path}.$at.old');
      }
    }
  }

  @override
  Future<String?> read(String key) async {
    final text = await _files.read(key);
    if (text == null || !text.startsWith(_mark)) return text;
    try {
      return await _run(_open, _key, text);
    } catch (_) {
      return null; // a damaged file: read from the server again
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final n = _turn[key] = (_turn[key] ?? 0) + 1;
    final sealed = await _run(_seal, _key, value);
    // Writes of one file land in the order they were asked for.
    await (_last[key] = (_last[key] ?? Future.value()).catchError((_) {}).then((_) async {
      if (n > (_done[key] ?? 0)) {
        _done[key] = n;
        await _files.write(key, sealed);
      }
    }));
  }

  final _turn = <String, int>{}, _done = <String, int>{};
  final _last = <String, Future<void>>{};
}
