/// The account picture made small on the device: the middle square of the
/// photo, [avatarSide] px, WebP, at most [AvatarStore.maxBytes].
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:webp_lossy/webp_lossy.dart';

import '../pieces/photo_size.dart' show averageDown;
import 'avatar_store.dart';

const avatarSide = 320;

/// Null when [original] can't be read as a picture.
Future<Uint8List?> shrinkAvatar(Uint8List original, {int maxBytes = AvatarStore.maxBytes}) async {
  final Uint8List rgba;
  final int w, h;
  try {
    // Decoded near twice the final size: a 12 MP photo never fills memory.
    final buffer = await ui.ImmutableBuffer.fromUint8List(original);
    final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
      final short = w < h ? w : h;
      if (short <= avatarSide * 2) return ui.TargetImageSize();
      final k = avatarSide * 2 / short;
      return ui.TargetImageSize(width: (w * k).round(), height: (h * k).round());
    });
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    w = image.width;
    h = image.height;
    final data = await image.toByteData();
    image.dispose();
    if (data == null || w == 0 || h == 0) return null;
    rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } catch (_) {
    return null;
  }
  final square = cropSquare(rgba, w, h);
  final s = w < h ? w : h;
  for (final side in [avatarSide, 256, 192]) {
    final n = s < side ? s : side;
    final px = averageDown(square, s, s, n, n);
    for (final q in [82, 72, 62, 50, 40]) {
      final out = encodeWebpLossy(px, n, n, quality: q, method: 2);
      if (out.length <= maxBytes) return out;
    }
  }
  return null;
}

/// The middle square of RGBA pixels [w] x [h].
Uint8List cropSquare(Uint8List rgba, int w, int h) {
  if (w == h) return rgba;
  final s = w < h ? w : h;
  final x0 = (w - s) ~/ 2, y0 = (h - s) ~/ 2;
  final out = Uint8List(s * s * 4);
  for (var y = 0; y < s; y++) {
    final from = ((y0 + y) * w + x0) * 4;
    out.setRange(y * s * 4, (y + 1) * s * 4, rgba, from);
  }
  return out;
}
