import 'dart:convert';
import 'dart:typed_data';

import '../models/common.dart';
import '../sync/sync_queue.dart';

/// Photos of «المعروضات» in a real shop.
///
/// A new photo is written on the device first, so it shows and survives a
/// restart offline, then the sync queue uploads it. Photos of other devices
/// are downloaded when first shown and kept.
///
/// A path is `<piece id>/<file>`; the server adds the shop's folder.
class PiecePhotos {
  PiecePhotos({required this.store, this.download, this.keepDownloads = true});

  final KeyValueStore store;

  /// Fetches a saved photo from the server (may throw when offline).
  final Future<Uint8List?> Function(String path)? download;

  /// Keep photos of other devices on this one.
  final bool keepDownloads;

  static const bucket = 'pieces';

  /// The server's limit for one photo.
  static const maxBytes = 1048576;

  /// Latest photos shown, so scrolling does not read the disk again.
  final _recent = <String, Uint8List>{};
  static const _recentMax = 40;

  static String _key(String path) => 'photo_${path.replaceAll('/', '_')}';

  static String extensionOf(Uint8List b) {
    if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'png';
    if (b.length > 11 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45) return 'webp';
    return 'jpg';
  }

  static String typeOf(String path) => path.endsWith('.png') ? 'image/png' : path.endsWith('.webp') ? 'image/webp' : 'image/jpeg';

  void _remember(String path, Uint8List bytes) {
    _recent.remove(path);
    _recent[path] = bytes;
    if (_recent.length > _recentMax) _recent.remove(_recent.keys.first);
  }

  /// Keeps a new photo on the device; returns its path.
  Future<String> add(String pieceId, Uint8List bytes) async {
    final path = '$pieceId/${newId()}.${extensionOf(bytes)}';
    await store.write(_key(path), base64Encode(bytes));
    _remember(path, bytes);
    return path;
  }

  /// The photo as kept on this device, or null.
  Future<Uint8List?> local(String path) async {
    final raw = await store.read(_key(path));
    return raw == null || raw.isEmpty ? null : base64Decode(raw);
  }

  Future<Uint8List?> read(String path) async {
    final hit = _recent[path];
    if (hit != null) {
      _remember(path, hit);
      return hit;
    }
    var bytes = await local(path);
    if (bytes == null) {
      try {
        bytes = await download?.call(path);
      } catch (_) {
        return null; // offline: the drawing shows until it can be fetched
      }
      if (bytes == null) return null;
      if (keepDownloads) await store.write(_key(path), base64Encode(bytes));
    }
    _remember(path, bytes);
    return bytes;
  }

  /// The server has it now.
  Future<void> sent(String path) async {
    if (!keepDownloads) await store.write(_key(path), '');
  }

  /// The photo was replaced or its piece deleted.
  Future<void> forget(String path) async {
    _recent.remove(path);
    await store.write(_key(path), '');
  }
}

/// A photo the server refuses for good (too big, not allowed…), as opposed to
/// a busy or unreachable server, which is tried again.
bool photoRefused(String? status) {
  final code = int.tryParse(status ?? '') ?? 0;
  return code >= 400 && code < 500 && code != 401 && code != 408 && code != 429;
}
