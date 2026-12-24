import 'dart:typed_data';

const photoMaxSide = 1000;

/// 80 was compared with the former JPEG 85 on jewellery photos (fine stones,
/// thin chains): no visible difference at twice the size, about 40% smaller.
const photoQuality = 80;

/// [w] x [h] fitted into [photoMaxSide]; never enlarged.
(int, int) photoSize(int w, int h) {
  final side = w > h ? w : h;
  if (side <= photoMaxSide) return (w, h);
  int fit(int v) => (v * photoMaxSide / side).round().clamp(1, photoMaxSide);
  return (fit(w), fit(h));
}

/// Shrinks RGBA pixels, each new pixel being the average of the area it
/// covers, so thin chains don't break up as with plain sampling.
Uint8List averageDown(Uint8List src, int w, int h, int nw, int nh) {
  if (nw == w && nh == h) return src;
  // Columns first (into rows of width [nw]), then rows; weights in 1/256.
  final (xStart, xWeight) = _spans(w, nw);
  final (yStart, yWeight) = _spans(h, nh);
  final line = Float64List(nw * 4), sum = Float64List(nw * 4);
  final out = Uint8List(nw * nh * 4);
  var loaded = -1;
  void load(int y) {
    if (loaded == y) return;
    loaded = y;
    final row = y * w * 4;
    var k = 0;
    for (var x = 0; x < nw; x++) {
      var r = 0.0, g = 0.0, b = 0.0, a = 0.0;
      for (var i = xStart[x]; i <= xStart[x + 1] && k < xWeight.length; i++) {
        final m = xWeight[k++];
        final p = row + i * 4;
        if (m == 0) continue;
        r += src[p] * m;
        g += src[p + 1] * m;
        b += src[p + 2] * m;
        a += src[p + 3] * m;
      }
      final o = x * 4;
      line[o] = r;
      line[o + 1] = g;
      line[o + 2] = b;
      line[o + 3] = a;
    }
  }

  var k = 0;
  for (var y = 0; y < nh; y++) {
    sum.fillRange(0, sum.length, 0);
    for (var i = yStart[y]; i <= yStart[y + 1] && k < yWeight.length; i++) {
      final m = yWeight[k++];
      if (m == 0) continue;
      load(i);
      for (var o = 0; o < sum.length; o++) {
        sum[o] += line[o] * m;
      }
    }
    final to = y * nw * 4;
    for (var o = 0; o < sum.length; o++) {
      out[to + o] = (sum[o] + 0.5).toInt().clamp(0, 255);
    }
  }
  return out;
}

/// For each of [n] new cells: the first old cell it touches, and how much of
/// every old cell from there to the next cell's first one it takes (the shares
/// of one new cell add up to 1).
(Int32List, Float64List) _spans(int old, int n) {
  final start = Int32List(n + 1);
  for (var i = 0; i <= n; i++) {
    start[i] = i * old ~/ n;
  }
  final weights = <double>[];
  final size = old / n;
  for (var i = 0; i < n; i++) {
    final from = i * old / n, to = (i + 1) * old / n;
    for (var c = start[i]; c <= start[i + 1]; c++) {
      final a = c > from ? c.toDouble() : from, b = c + 1 < to ? c + 1.0 : to;
      weights.add(c < old && b > a ? (b - a) / size : 0);
    }
  }
  return (start, Float64List.fromList(weights));
}

/// Whether every pixel is opaque.
bool isOpaque(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 255) return false;
  }
  return true;
}
