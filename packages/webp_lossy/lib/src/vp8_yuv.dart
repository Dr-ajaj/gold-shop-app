/// RGB to YUV 4:2:0 conversion, the first step of lossy encoding.
library;

import 'dart:math' as math;
import 'dart:typed_data';


/// A picture in the planar form VP8 codes: full-resolution luma, chroma at
/// half resolution in both directions.
class VP8Yuv {
  VP8Yuv(this.width, this.height, this.y, this.u, this.v);

  final int width;
  final int height;

  /// Luma, `width * height`, one byte per pixel.
  final Uint8List y;

  /// Chroma, `uvWidth * uvHeight` each.
  final Uint8List u;
  final Uint8List v;

  int get uvWidth => (width + 1) >> 1;
  int get uvHeight => (height + 1) >> 1;
}

// Fixed-point precision of the RGB->YUV matrix.
const _yuvFix = 16;
const _yuvHalf = 1 << (_yuvFix - 1);

// Chroma is averaged in a lightly compressed space rather than on the raw
// bytes: averaging gamma-encoded values darkens edges, and at 4:2:0 that shows
// up as a color shift along every hard boundary. libwebp uses an exponent of
// 0.80 with a 12-bit linear representation.
const _gammaFix = 12; // fixed-point precision of a linear value
const _gammaTabFix = 7; // fractional bits of the table index
const _gammaTabSize = 1 << (_gammaFix - _gammaTabFix);
const _gammaScale = (1 << _gammaFix) - 1;
const _gammaTabRounder = 1 << (_gammaTabFix - 1);
const _gamma = 0.80;

final _gammaToLinear = () {
  final table = Uint16List(256);
  for (var v = 0; v <= 255; v++) {
    table[v] = (math.pow(v / 255, _gamma) * _gammaScale + 0.5).toInt();
  }
  return table;
}();

final _linearToGamma = () {
  final table = Int32List(_gammaTabSize + 1);
  const scale = (1 << _gammaTabFix) / _gammaScale;
  for (var v = 0; v <= _gammaTabSize; v++) {
    table[v] = (255 * math.pow(scale * v, 1 / _gamma) + 0.5).toInt();
  }
  return table;
}();

/// Converts a sum of up to four linear values back to gamma space, keeping the
/// factor of four in the result (so the output is scaled by 4).
@pragma('vm:prefer-inline')
int _toGamma(int sum, int shift) {
  final v = sum << shift;
  final pos = v >> (_gammaTabFix + 2);
  final x = v & ((1 << (_gammaTabFix + 2)) - 1);
  final v0 = _linearToGamma[pos];
  final v1 = _linearToGamma[pos + 1];
  return (v1 * x + v0 * ((1 << (_gammaTabFix + 2)) - x) + _gammaTabRounder) >>
      _gammaTabFix;
}

@pragma('vm:prefer-inline')
int _rgbToY(int r, int g, int b) =>
    (16839 * r + 33059 * g + 6420 * b + _yuvHalf + (16 << _yuvFix)) >> _yuvFix;

/// Clips a chroma value given at [_yuvFix] + 2 precision.
@pragma('vm:prefer-inline')
int _clipUV(int uv) {
  final v = (uv + (_yuvHalf << 2) + (128 << (_yuvFix + 2))) >> (_yuvFix + 2);
  return v & ~0xff == 0
      ? v
      : v < 0
          ? 0
          : 255;
}

/// Converts [rgba] (four bytes per pixel, alpha ignored) to the planes VP8
/// codes. Chroma is the average of each 2x2 block.
VP8Yuv importYuv(Uint8List rgba, int width, int height) {
  final uvWidth = (width + 1) >> 1;
  final uvHeight = (height + 1) >> 1;
  final y = Uint8List(width * height);
  final u = Uint8List(uvWidth * uvHeight);
  final v = Uint8List(uvWidth * uvHeight);

  final stride = 4 * width;
  // Accumulated 2x2 sums, as r, g, b, unused per chroma sample.
  final tmp = Int32List(4 * uvWidth);

  var row = 0;
  var uvRow = 0;
  for (; row + 1 < height; row += 2, uvRow++) {
    final top = row * stride;
    _rowToY(rgba, top, y, row * width, width);
    _rowToY(rgba, top + stride, y, (row + 1) * width, width);
    _accumulateRGB(rgba, top, stride, tmp, width);
    _rowsToUV(tmp, u, v, uvRow * uvWidth, uvWidth);
  }
  if (row < height) {
    // Odd last row: the 2x2 block degenerates to 1x2, so the pair sum is
    // doubled to stay on the same scale.
    final top = row * stride;
    _rowToY(rgba, top, y, row * width, width);
    _accumulateRGB(rgba, top, 0, tmp, width);
    _rowsToUV(tmp, u, v, uvRow * uvWidth, uvWidth);
  }

  return VP8Yuv(width, height, y, u, v);
}

void _rowToY(Uint8List rgba, int src, Uint8List y, int dst, int width) {
  for (var i = 0; i < width; i++, src += 4) {
    y[dst + i] = _rgbToY(rgba[src], rgba[src + 1], rgba[src + 2]);
  }
}

/// Averages each 2x2 block in linear space. [stride] is zero on the last row of
/// an odd-height image, which makes every read hit the same row twice.
void _accumulateRGB(
    Uint8List rgba, int src, int stride, Int32List dst, int width) {
  final toLinear = _gammaToLinear;
  var i = 0;
  var j = src;
  for (; i < (width >> 1); i++, j += 8) {
    final k = j + stride;
    dst[4 * i] = _toGamma(
        toLinear[rgba[j]] +
            toLinear[rgba[j + 4]] +
            toLinear[rgba[k]] +
            toLinear[rgba[k + 4]],
        0);
    dst[4 * i + 1] = _toGamma(
        toLinear[rgba[j + 1]] +
            toLinear[rgba[j + 5]] +
            toLinear[rgba[k + 1]] +
            toLinear[rgba[k + 5]],
        0);
    dst[4 * i + 2] = _toGamma(
        toLinear[rgba[j + 2]] +
            toLinear[rgba[j + 6]] +
            toLinear[rgba[k + 2]] +
            toLinear[rgba[k + 6]],
        0);
  }
  if (width & 1 != 0) {
    final k = j + stride;
    dst[4 * i] = _toGamma(toLinear[rgba[j]] + toLinear[rgba[k]], 1);
    dst[4 * i + 1] = _toGamma(toLinear[rgba[j + 1]] + toLinear[rgba[k + 1]], 1);
    dst[4 * i + 2] = _toGamma(toLinear[rgba[j + 2]] + toLinear[rgba[k + 2]], 1);
  }
}

void _rowsToUV(Int32List rgb, Uint8List u, Uint8List v, int dst, int width) {
  for (var i = 0; i < width; i++) {
    final r = rgb[4 * i];
    final g = rgb[4 * i + 1];
    final b = rgb[4 * i + 2];
    u[dst + i] = _clipUV(-9719 * r - 19081 * g + 28800 * b);
    v[dst + i] = _clipUV(28800 * r - 24116 * g - 4684 * b);
  }
}
