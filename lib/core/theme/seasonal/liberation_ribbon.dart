import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Syrian liberation day (8 December): a small flag ribbon across the
/// top-left corner of every screen. Shows by date only (no switch, no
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

  static const double size = 72;
  static const _green = Color(0xFF007A3D);
  static const _white = Color(0xFFFFFFFF);
  static const _black = Color(0xFF000000);
  static const _red = Color(0xFFCE1126);

  /// Stripes run along x + y = c; green nearest the corner.
  static const double _c0 = 34, _w = 12;

  @override
  void paint(Canvas canvas, Size s) {
    final colors = [_green, _white, _black];
    for (var i = 0; i < 3; i++) {
      final a = _c0 + i * _w, b = a + _w;
      final p = Path()
        ..moveTo(a, 0)
        ..lineTo(b, 0)
        ..lineTo(0, b)
        ..lineTo(0, a)
        ..close();
      canvas.drawPath(p, Paint()..color = colors[i]);
    }
    // Three red stars on the white stripe.
    final mid = _c0 + _w * 1.5;
    final red = Paint()..color = _red;
    for (final t in const [-18.0, 0.0, 18.0]) {
      canvas.drawPath(_star(Offset((mid + t) / 2, (mid - t) / 2), 4.2), red);
    }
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
