import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:webp_lossy/webp_lossy.dart';

import 'photo_size.dart';

/// The small photo, or null when [original] should be kept as it is (can't be
/// read, or is already the smaller one).
Future<Uint8List?> shrinkPhoto(Uint8List original) async {
  final Uint8List rgba;
  final int w, h;
  try {
    final codec = await ui.instantiateImageCodec(original);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    w = image.width;
    h = image.height;
    final data = await image.toByteData();
    image.dispose();
    if (data == null) return null;
    rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } catch (_) {
    return null;
  }
  final (nw, nh) = photoSize(w, h);
  final (pixels, webp) = await Isolate.run(() {
    final small = averageDown(rgba, w, h, nw, nh);
    // A cut-out piece keeps its transparency: PNG as before.
    return isOpaque(small) ? (null, encodeWebpLossy(small, nw, nh, quality: photoQuality)) : (small, null);
  });
  final result = webp ?? (nw == w ? null : await _png(pixels!, nw, nh));
  return result == null || (nw == w && result.length >= original.length) ? null : result;
}

Future<Uint8List?> _png(Uint8List rgba, int w, int h) async {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, done.complete);
  final image = await done.future;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}
