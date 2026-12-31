import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;
import 'package:webp_lossy/webp_lossy.dart';

import 'photo_size.dart';

/// The small photo, or null when [original] should be kept as it is (can't be
/// read, or is already the smaller one).
Future<Uint8List?> shrinkPhoto(Uint8List original) async {
  final url = web.URL.createObjectURL(web.Blob([original.toJS].toJS));
  try {
    final img = web.HTMLImageElement()..src = url;
    await img.decode().toDart; // turned upright by the browser
    final w = img.naturalWidth, h = img.naturalHeight;
    if (w == 0 || h == 0) return null;
    final (nw, nh) = photoSize(w, h);
    final canvas = web.HTMLCanvasElement()
      ..width = nw
      ..height = nh;
    final c = canvas.context2D
      ..imageSmoothingEnabled = true
      ..imageSmoothingQuality = 'high'
      ..drawImage(img, 0, 0, nw, nh);
    var out = await _blob(canvas, 'image/webp', photoQuality / 100);
    if (out == null) {
      // Safari: less effort, as the page waits meanwhile (3% bigger, a third of
      // the time). A cut-out piece keeps its transparency: PNG as before.
      final rgba = c.getImageData(0, 0, nw, nh).data.toDart;
      out = isOpaque(rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.length))
          ? encodeWebpLossy(rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.length), nw, nh, quality: photoQuality, method: 2)
          : await _blob(canvas, 'image/png', 1);
    }
    return out == null || (nw == w && out.length >= original.length) ? null : out;
  } catch (_) {
    return null;
  } finally {
    web.URL.revokeObjectURL(url);
  }
}

/// Null when the browser can't write [type] (it hands over a PNG instead).
Future<Uint8List?> _blob(web.HTMLCanvasElement canvas, String type, double quality) async {
  final done = Completer<web.Blob?>();
  canvas.toBlob((web.Blob? b) { done.complete(b); }.toJS, type, quality.toJS);
  final blob = await done.future;
  if (blob == null || blob.type != type) return null;
  return (await blob.arrayBuffer().toDart).toDart.asUint8List();
}
