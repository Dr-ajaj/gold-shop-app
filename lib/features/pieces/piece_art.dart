import 'dart:math' as math;

import 'package:gold_shop_app/data/contracts.dart';
import 'package:material_ui/material_ui.dart';

/// Flat drawing of a piece kind, shown until the piece has its own photo.
class PieceArt extends StatelessWidget {
  const PieceArt(this.category, {super.key});
  final PieceCategory category;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _PieceArtPainter(category), size: Size.infinite);
}

const _gold = Color(0xFFC9A24B);
const _dark = Color(0xFF8F6B22);
const _light = Color(0xFFEBD393);
const _stone = Color(0xFFF7FAFC);

class _PieceArtPainter extends CustomPainter {
  const _PieceArtPainter(this.category);
  final PieceCategory category;

  @override
  bool shouldRepaint(_PieceArtPainter old) => old.category != category;

  /// Everything is drawn on a 100 × 100 board centred in the box.
  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height) / 100;
    canvas
      ..save()
      ..translate((size.width - 100 * s) / 2, (size.height - 100 * s) / 2)
      ..scale(s);
    switch (category) {
      case PieceCategory.rings:
        _band(canvas, const Offset(50, 60), 23, 23, 6);
        _gem(canvas, const Offset(50, 29), 12);
      case PieceCategory.bands:
        _band(canvas, const Offset(41, 54), 21, 21, 9);
        _band(canvas, const Offset(61, 54), 21, 21, 9);
      case PieceCategory.bracelets:
        _band(canvas, const Offset(50, 50), 34, 27, 8);
        for (var i = 0; i < 22; i++) {
          final a = i * math.pi / 11;
          final p = Offset(50 + 34 * math.cos(a), 50 + 27 * math.sin(a));
          final d = Offset(math.cos(a + .7), math.sin(a + .7)) * 3.2;
          canvas.drawLine(p - d, p + d, _line(_dark, 1.1));
        }
      case PieceCategory.earrings:
        for (final x in [31.0, 69.0]) {
          canvas.drawArc(Rect.fromCircle(center: Offset(x, 25), radius: 6), math.pi * .8, math.pi * 1.5, false, _line(_dark, 1.8));
          _bead(canvas, Offset(x, 33), 3.5);
          _band(canvas, Offset(x, 55), 14, 18, 5);
          _gem(canvas, Offset(x, 55), 6);
        }
      case PieceCategory.necklaces:
        _beads(canvas, const Offset(50, 22), 34, 46, 21, graded: true);
        _gem(canvas, const Offset(50, 76), 8);
      case PieceCategory.chains:
        for (var i = 0; i <= 26; i++) {
          final a = math.pi * i / 26;
          final p = Offset(50 + 32 * math.cos(a), 18 + 60 * math.sin(a));
          canvas
            ..save()
            ..translate(p.dx, p.dy)
            ..rotate(math.atan2(60 * math.cos(a), -32 * math.sin(a)));
          final link = Rect.fromCenter(center: Offset.zero, width: i.isEven ? 8 : 6, height: i.isEven ? 5 : 2);
          canvas
            ..drawOval(link, _line(_dark, 2.6))
            ..drawOval(link, _line(_gold, 1.6))
            ..restore();
        }
      case PieceCategory.pendants:
        canvas
          ..drawLine(const Offset(24, 10), const Offset(50, 36), _line(_dark, 1.6))
          ..drawLine(const Offset(76, 10), const Offset(50, 36), _line(_dark, 1.6));
        _band(canvas, const Offset(50, 38), 4, 5, 2);
        final heart = Path()
          ..moveTo(50, 84)
          ..cubicTo(16, 62, 24, 40, 38, 42)
          ..cubicTo(45, 43, 49, 48, 50, 53)
          ..cubicTo(51, 48, 55, 43, 62, 42)
          ..cubicTo(76, 40, 84, 62, 50, 84)
          ..close();
        canvas
          ..drawPath(heart, _fill(_gold))
          ..drawPath(heart, _line(_dark, 1.6))
          ..drawArc(const Rect.fromLTWH(31, 48, 14, 16), math.pi, math.pi * .45, false, _line(_light, 2.4));
      case PieceCategory.sets:
        _beads(canvas, const Offset(50, 12), 31, 38, 17, graded: true);
        _gem(canvas, const Offset(50, 57), 6);
        for (final x in [22.0, 78.0]) {
          _bead(canvas, Offset(x, 66), 3);
          _gem(canvas, Offset(x, 76), 5.5);
        }
        _band(canvas, const Offset(50, 83), 9, 9, 3);
        _gem(canvas, const Offset(50, 71.5), 4);
      case PieceCategory.bars:
        final face = RRect.fromRectAndRadius(const Rect.fromLTWH(29, 16, 42, 68), const Radius.circular(4));
        canvas
          ..drawRRect(face, _fill(_gold))
          ..drawRRect(face, _line(_dark, 1.6))
          ..drawRRect(face.deflate(4.5), _line(_light, 1.4))
          ..drawCircle(const Offset(50, 36), 8, _line(_dark, 1.4));
        for (final (y, w) in [(54.0, 20.0), (61.0, 14.0), (71.0, 22.0)]) {
          canvas.drawLine(Offset(50 - w / 2, y), Offset(50 + w / 2, y), _line(_dark, 1.8));
        }
    }
    canvas.restore();
  }

  Paint _fill(Color c) => Paint()..color = c;
  Paint _line(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round;

  void _band(Canvas canvas, Offset o, double rx, double ry, double w) {
    final r = Rect.fromCenter(center: o, width: rx * 2, height: ry * 2);
    canvas
      ..drawOval(r, _line(_dark, w + 2))
      ..drawOval(r, _line(_gold, w))
      ..drawArc(r, math.pi * 1.08, math.pi * .38, false, _line(_light, w * .32));
  }

  void _bead(Canvas canvas, Offset o, double r) => canvas
    ..drawCircle(o, r, _fill(_gold))
    ..drawCircle(o, r, _line(_dark, 1))
    ..drawCircle(o - Offset(r * .3, r * .3), r * .25, _fill(_light));

  void _beads(Canvas canvas, Offset top, double rx, double ry, int n, {bool graded = false}) {
    for (var i = 0; i < n; i++) {
      final a = math.pi * i / (n - 1);
      _bead(canvas, Offset(top.dx + rx * math.cos(a), top.dy + ry * math.sin(a)), graded ? 2.2 + 2.2 * math.sin(a) : 3);
    }
  }

  /// Brilliant-cut stone seen from the side.
  void _gem(Canvas canvas, Offset o, double r) {
    final p = Path()
      ..moveTo(o.dx - r * .55, o.dy - r * .6)
      ..lineTo(o.dx + r * .55, o.dy - r * .6)
      ..lineTo(o.dx + r, o.dy - r * .1)
      ..lineTo(o.dx, o.dy + r * .9)
      ..lineTo(o.dx - r, o.dy - r * .1)
      ..close();
    final edge = _line(_dark, 1.2)..strokeJoin = StrokeJoin.round;
    canvas
      ..drawPath(p, _fill(_stone))
      ..drawPath(p, edge)
      ..drawLine(Offset(o.dx - r, o.dy - r * .1), Offset(o.dx + r, o.dy - r * .1), _line(_dark, .8))
      ..drawLine(Offset(o.dx - r * .35, o.dy - r * .1), Offset(o.dx, o.dy + r * .9), _line(_dark, .7))
      ..drawLine(Offset(o.dx + r * .35, o.dy - r * .1), Offset(o.dx, o.dy + r * .9), _line(_dark, .7));
  }
}
