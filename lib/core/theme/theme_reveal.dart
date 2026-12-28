import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// «الثيم»: the new look spreads from the switch over the whole screen as a
/// growing circle (dark on), and the dark one shrinks back into the switch
/// the same way (dark off).
///
/// The screen as it was is kept as a picture, the theme changes underneath at
/// once, and the picture is drawn over it outside (on) or inside (off) a
/// circle around the switch until the circle has crossed the screen.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});
  final Widget child;

  /// True while a reveal runs: the app changes its theme without the usual
  /// colour blend, the circle is the animation.
  static bool switching = false;

  static ThemeRevealState? maybeOf(BuildContext context) => context.findAncestorStateOfType<ThemeRevealState>();

  @override
  State<ThemeReveal> createState() => ThemeRevealState();
}

class ThemeRevealState extends State<ThemeReveal> with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  ui.Image? _old;
  Offset _center = Offset.zero;
  bool _grow = true;

  @override
  void dispose() {
    _anim.dispose();
    _old?.dispose();
    super.dispose();
  }

  /// Changes the theme with [apply], the circle centred on [origin] (global).
  /// [toDark] = the circle grows (the dark look spreads); false = it shrinks.
  Future<void> run({required Offset origin, required bool toDark, required VoidCallback apply}) async {
    if (_old != null) return; // one at a time
    final box = _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (box == null || still || box.debugNeedsPaint) {
      apply();
      return;
    }
    final ui.Image picture;
    try {
      picture = await box.toImage(pixelRatio: View.of(context).devicePixelRatio);
    } catch (_) {
      apply();
      return;
    }
    if (!mounted) {
      picture.dispose();
      apply();
      return;
    }
    ThemeReveal.switching = true;
    setState(() {
      _old = picture;
      _center = box.globalToLocal(origin);
      _grow = toDark;
    });
    apply();
    try {
      await _anim.forward(from: 0).orCancel;
    } on TickerCanceled {
      // closed while running
    }
    ThemeReveal.switching = false;
    if (!mounted) return;
    setState(() {
      _old?.dispose();
      _old = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (old != null)
          Positioned.fill(
            // No taps reach the screen under the picture while it moves.
            child: AbsorbPointer(
              child: AnimatedBuilder(
                animation: _anim,
                builder: (_, _) => CustomPaint(painter: RevealPainter(old, center: _center, t: Curves.easeInOutCubic.transform(_anim.value), grow: _grow)),
              ),
            ),
          ),
      ],
    );
  }
}

/// Radius of a circle around [center] that covers all of [size].
double revealRadius(Size size, Offset center) => [
  center,
  center - Offset(size.width, 0),
  center - Offset(0, size.height),
  center - Offset(size.width, size.height),
].map((o) => o.distance).reduce(math.max);

/// The path the old screen keeps at [t] (0..1): everything but a growing
/// circle ([grow]), or a shrinking circle.
Path revealKeep(Size size, Offset center, double t, {required bool grow}) {
  final max = revealRadius(size, center);
  final circle = Path()..addOval(Rect.fromCircle(center: center, radius: (grow ? t : 1 - t) * max));
  return grow ? Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), circle) : circle;
}

/// Draws [image] (the screen before the change) where it is kept.
class RevealPainter extends CustomPainter {
  RevealPainter(this.image, {required this.center, required this.t, required this.grow});
  final ui.Image image;
  final Offset center;
  final double t;
  final bool grow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipPath(revealKeep(size, center, t, grow: grow));
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(RevealPainter old) => old.t != t || old.image != image || old.center != center || old.grow != grow;
}

/// The same circle over a live widget (the preview pictures draw a moment of
/// the change with two screens instead of a picture).
class RevealClip extends CustomClipper<Path> {
  const RevealClip({required this.center, required this.t, required this.grow});
  final Offset center;
  final double t;
  final bool grow;

  @override
  Path getClip(Size size) => revealKeep(size, center, t, grow: grow);

  @override
  bool shouldReclip(RevealClip old) => old.t != t || old.center != center || old.grow != grow;
}
