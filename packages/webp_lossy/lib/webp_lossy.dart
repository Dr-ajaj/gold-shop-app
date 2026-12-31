/// Lossy WebP encoder in plain Dart, so every platform of the app (Windows and
/// Safari included, which have no WebP encoder of their own) writes the same
/// format.
///
/// The files in `src/` are taken from the `image` package 4.14.0 (a port of
/// libwebp), cut down to opaque lossy pictures. The package itself can't be
/// used yet: it needs `archive` 4 and `excel` still needs `archive` 3. When
/// that changes, replace this package with `image`. See LICENSE.
library;

import 'dart:typed_data';

import 'src/vp8_config.dart';
import 'src/vp8_encoder.dart';
import 'src/vp8_yuv.dart';

/// The longest side the format can hold.
const webpMaxSide = 16383;

/// Encodes [rgba] (four bytes per pixel, rows from the top; alpha is ignored).
///
/// [quality] is 0 to 100, [method] (effort) 0 to 6 as in libwebp's `cwebp -m`.
Uint8List encodeWebpLossy(Uint8List rgba, int width, int height, {int quality = 80, int method = 4}) {
  if (width < 1 || height < 1 || width > webpMaxSide || height > webpMaxSide) throw ArgumentError('WebP size $width x $height');
  if (rgba.length < width * height * 4) throw ArgumentError('rgba is too short for $width x $height');
  final frame = VP8Encoder(VP8Config(quality: quality.toDouble(), method: method), importYuv(rgba, width, height)).encode();

  // RIFF container with the one 'VP8 ' chunk; chunks have an even length.
  final padded = frame.length + (frame.length & 1);
  final out = Uint8List(20 + padded);
  final d = ByteData.sublistView(out);
  void tag(int at, String s) => out.setRange(at, at + 4, s.codeUnits);
  tag(0, 'RIFF');
  d.setUint32(4, 12 + padded, Endian.little);
  tag(8, 'WEBP');
  tag(12, 'VP8 ');
  d.setUint32(16, frame.length, Endian.little);
  out.setRange(20, 20 + frame.length, frame);
  return out;
}
