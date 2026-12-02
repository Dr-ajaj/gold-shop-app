import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'seasonal_theme.dart';

/// Seasonal decoration along the top edge of [child] (winter: an irregular
/// snow cap with a few drips). Without a seasonal theme it returns [child]
/// itself, so the normal look is untouched. The shape comes from [seed]
/// (stable per element, never regenerated per frame); give every wrapped
/// element its own seed.
class SnowCap extends StatelessWidget {
  const SnowCap({super.key, required this.seed, required this.child, this.radius = 14});

  /// Names the element (e.g. 'pricesCard'); the shape is derived from it.
  final String seed;

  /// Corner radius of [child]'s top corners (a 48 px pill: 24).
  final double radius;
  final Widget child;

  /// Height of the cap above the top edge and how far drips hang below it.
  static const rise = 12.0, hang = 12.0;

  @override
  Widget build(BuildContext context) {
    final theme = context.seasonal;
    if (theme != SeasonalTheme.winter) return child;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough, // the child keeps its own constraints
      children: [
        child,
        Positioned(
          top: -rise,
          left: 0,
          right: 0,
          height: rise + hang,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: seasonalTransition,
              builder: (_, v, w) => Opacity(opacity: v, child: w),
              child: CustomPaint(painter: SnowCapPainter(seed: stableSeed(seed), radius: radius)),
            ),
          ),
        ),
      ],
    );
  }
}

/// FNV-1a of [s]: the same number on every run and platform.
int stableSeed(String s) {
  var h = 0x811c9dc5;
  for (final u in s.codeUnits) {
    h ^= u;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// The cap: white fill, 1 px #C9D8E4 outline. The child's top edge is at
/// y = [SnowCap.rise] of this painter's box.
class SnowCapPainter extends CustomPainter {
  SnowCapPainter({required this.seed, this.radius = 14});
  final int seed;
  final double radius;

  static const fillColor = Colors.white;
  static const strokeColor = Color(0xFFC9D8E4);

  Path? _path;
  Size? _forSize;

  /// Outline of the cap for a box of [size] (deterministic for [seed]).
  Path buildPath(Size size) {
    final r = math.Random(seed);
    final w = size.width;
    final edge = SnowCap.rise; // child's top edge
    const base = 2.2; // snow lying below the edge line
    final rad = radius.clamp(0.0, w / 2).toDouble();
    // Ends hug the rounded corners a little.
    final inset = math.max(2.0, rad * .55);
    double cornerY(double x) {
      final d = x < rad ? rad - x : (x > w - rad ? x - (w - rad) : 0.0);
      return rad - math.sqrt(math.max(0, rad * rad - d * d));
    }

    final xs = inset, xe = w - inset;
    final span = xe - xs;
    // Bumps along the top: irregular widths and heights.
    final pts = <Offset>[];
    var x = xs;
    while (x < xe) {
      final hgt = 3.0 + math.pow(r.nextDouble(), .7) * (SnowCap.rise - 4.0);
      pts.add(Offset(x, edge - hgt));
      x += 10 + r.nextDouble() * 22;
    }
    pts.add(Offset(xe, edge - 2 - r.nextDouble() * 2));

    final p = Path()..moveTo(xs, edge + cornerY(xs) + base * .5);
    p.quadraticBezierTo(xs - 1, pts.first.dy + 2, pts.first.dx + 2, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final a = pts[i], b = pts[i + 1];
      final mid = Offset((a.dx + b.dx) / 2, math.min(a.dy, b.dy) - 1.5 - r.nextDouble() * 2);
      p.quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy);
    }
    p.quadraticBezierTo(xe + 1, edge, xe, edge + cornerY(xe) + base * .5);

    // Bottom edge back to the start, with 1–3 drips hanging down.
    final drips = 1 + r.nextInt(3);
    final dx = <double>[for (var i = 0; i < drips; i++) xs + span * (.12 + .76 * ((i + r.nextDouble() * .8) / drips))]..sort((a, b) => b.compareTo(a));
    for (final d in dx) {
      final dw = 3.0 + r.nextDouble() * 2.5;
      final len = 4.0 + r.nextDouble() * (SnowCap.hang - 5);
      final y0 = edge + cornerY(d) + base;
      p.lineTo(d + dw, y0);
      p.cubicTo(d + dw * .55, y0 + len * .25, d + dw * .9, y0 + len, d, y0 + len);
      p.cubicTo(d - dw * .9, y0 + len, d - dw * .55, y0 + len * .25, d - dw, y0);
    }
    p.lineTo(xs + 2, edge + cornerY(xs + 2) + base);
    p.close();
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 8) return;
    if (_path == null || _forSize != size) {
      _path = buildPath(size);
      _forSize = size;
    }
    canvas.drawPath(_path!, Paint()..color = fillColor);
    canvas.drawPath(
      _path!,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = strokeColor,
    );
  }

  @override
  bool shouldRepaint(SnowCapPainter old) => old.seed != seed || old.radius != radius;
}
