import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Syrian liberation day (8 December): a small flag ribbon across the
/// top-left corner of every screen: wavy, translucent, with folds. Shows by date only (no switch, no
/// server), decoration only: taps pass through.
class LiberationRibbon extends StatelessWidget {
  const LiberationRibbon({super.key, required this.child});

  final Widget child;

  /// Days the ribbon shows (device date).
  static bool showsOn(DateTime d) => d.month == 12 && d.day >= 6 && d.day <= 15;

  @override
  Widget build(BuildContext context) {
    if (!showsOn(DateTime.now())) return child;
    return Stack(
      children: [
        child,
        const Positioned(
          left: 0,
          top: 0,
          child: IgnorePointer(child: CustomPaint(size: Size.square(_RibbonPainter.size), painter: _RibbonPainter())),
        ),
      ],
    );
  }
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter();

  static const double size = 240;

  // Wavy band from the left edge to the top edge (logical px).
  static const _p0 = Offset(-30, 200), _p1 = Offset(200, -30);
  static const double _w = 22, _amp = 9, _waves = 1.5, _opacity = 0.5;
  static const int _n = 60;
  static final _normal = const Offset(-1, -1) / math.sqrt2; // towards the corner

  static Offset _center(double t) => _p0 + (_p1 - _p0) * t + _normal * (_amp * math.sin(2 * math.pi * _waves * t));
  static Offset _edge(double t, double off) => _center(t) + _normal * off;

  static Path _stripe(double a, double b) {
    final p = Path()..moveTo(_edge(0, a).dx, _edge(0, a).dy);
    for (var i = 1; i <= _n; i++) {
      final e = _edge(i / _n, a);
      p.lineTo(e.dx, e.dy);
    }
    for (var i = _n; i >= 0; i--) {
      final e = _edge(i / _n, b);
      p.lineTo(e.dx, e.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final bounds = Offset.zero & s;
    canvas.saveLayer(bounds, Paint()..color = const Color(0xFF000000).withValues(alpha: _opacity));
    const stripes = [(1.5, 0.5, Color(0xFF007A3D)), (0.5, -0.5, Color(0xFFFFFFFF)), (-0.5, -1.5, Color(0xFF141414))];
    for (final (a, b, c) in stripes) {
      canvas.drawPath(_stripe(a * _w, b * _w), Paint()..color = c);
    }
    final red = Paint()..color = const Color(0xFFCE1126);
    for (final t in const [0.36, 0.5, 0.64]) {
      canvas.drawPath(_star(_center(t), 7), red);
    }
    // Fabric folds: darker / lighter along the band, only over the flag.
    const k = 24;
    final colors = <Color>[], stops = <double>[];
    for (var i = 0; i <= k; i++) {
      final t = i / k, f = 0.22 * math.cos(2 * math.pi * _waves * t);
      colors.add(f > 0 ? const Color(0xFF000000).withValues(alpha: f) : const Color(0xFFFFFFFF).withValues(alpha: -f * 0.6));
      stops.add(t);
    }
    canvas.drawRect(
      bounds,
      Paint()
        ..blendMode = BlendMode.srcATop
        ..shader = ui.Gradient.linear(_p0, _p1, colors, stops),
    );
    canvas.restore();
  }

  static Path _star(Offset c, double r) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final rr = i.isEven ? r : r * 0.42;
      final ang = -math.pi / 2 + i * math.pi / 5;
      final pt = c + Offset(rr * math.cos(ang), rr * math.sin(ang));
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
