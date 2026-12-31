/// «صورة الحساب» (Saudi base): each account's own small picture, kept on the
/// device and, where the server takes it, in the shop's photo bucket at
/// `<shop>/avatars/<user id>.webp` (proposed server rules: 2026-12-30).
///
/// The device copy always wins on this device: a picture that the server
/// refuses (old server rules, offline) stays here and shows all the same.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../sync/sync_queue.dart' show KeyValueStore, MemoryStore;

class AvatarStore extends ChangeNotifier {
  AvatarStore({KeyValueStore? store, this.upload, this.download, this.remove}) : store = store ?? MemoryStore();

  final KeyValueStore store;

  /// Sends the picture of [userId] to the server (throws when refused).
  final Future<void> Function(String userId, Uint8List bytes)? upload;

  /// The server's picture of [userId], or null.
  final Future<Uint8List?> Function(String userId)? download;

  /// Deletes the server's picture of [userId].
  final Future<void> Function(String userId)? remove;

  /// Biggest picture kept (bytes): the owner's «حجم صغير مشان المساحة».
  static const maxBytes = 90 * 1024;

  /// Path in the bucket, after the shop's folder.
  static String pathOf(String userId) => 'avatars/$userId.webp';

  static String _key(String userId) => 'avatar_$userId';

  final _mem = <String, Uint8List?>{};
  final _asked = <String>{};

  /// The picture of [userId]: the device copy, else (once per run) the
  /// server's. '' on the device = removed here, never fetched back.
  Future<Uint8List?> read(String userId) async {
    if (_mem.containsKey(userId)) return _mem[userId];
    final raw = await store.read(_key(userId));
    if (raw != null) return _mem[userId] = raw.isEmpty ? null : base64Decode(raw);
    if (download == null || !_asked.add(userId)) return null;
    try {
      final b = await download!(userId);
      if (b == null || b.isEmpty || b.length > maxBytes * 2) return null;
      await store.write(_key(userId), base64Encode(b));
      return _mem[userId] = b;
    } catch (_) {
      return null; // none on the server, or offline
    }
  }

  /// Keeps [bytes] as the picture of [userId]; true when the server has it
  /// too, false when it stays on this device only.
  Future<bool> save(String userId, Uint8List bytes) async {
    await store.write(_key(userId), base64Encode(bytes));
    _mem[userId] = bytes;
    notifyListeners();
    if (upload == null) return false;
    try {
      await upload!(userId, bytes);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Back to the letter.
  Future<void> clear(String userId) async {
    await store.write(_key(userId), '');
    _mem[userId] = null;
    notifyListeners();
    try {
      await remove?.call(userId);
    } catch (_) {}
  }
}
