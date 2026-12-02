import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Falling snow drawn over [child] while [enabled]. Never takes a tap
/// ([IgnorePointer]); one [CustomPainter] repainted from a [Ticker] inside
/// its own [RepaintBoundary], so the screens below are not rebuilt or
/// repainted. Paused while the app is in the background. With
/// reduce-motion (`MediaQuery.disableAnimations`) fewer, slower flakes.
class SnowOverlay extends StatelessWidget {
  const SnowOverlay({super.key, required this.enabled, required this.child, this.seed = 7});
  final bool enabled;
  final Widget child;

  /// Random seed of the flake field (tests / screenshots).
  final int seed;

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.passthrough,
    children: [
      child,
      Positioned.fill(
        child: IgnorePointer(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: enabled ? SnowField(key: const ValueKey('snowField'), seed: seed) : const SizedBox.shrink(),
          ),
        ),
      ),
    ],
  );
}

/// The animated flakes (fills its box).
class SnowField extends StatefulWidget {
  const SnowField({super.key, this.seed = 7});
  final int seed;

  /// Flakes per screen area (clamped to [minFlakes]..[maxFlakes]).
  static const minFlakes = 60, maxFlakes = 90, reducedFlakes = 24;

  @override
  State<SnowField> createState() => _SnowFieldState();
}

class _SnowFieldState extends State<SnowField> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier<double>(0);
  Duration _last = Duration.zero;
  double _t = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker.start();
  }

  void _tick(Duration d) {
    final dt = (d - _last).inMicroseconds / 1e6;
    _last = d;
    _t += dt.clamp(0, .1); // no jump after a pause
    _time.value = _t;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!active && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey('snowPaint'),
        size: Size.infinite,
        painter: SnowPainter(time: _time, seed: widget.seed, reduceMotion: reduce),
      ),
    );
  }
}

class _Flake {
  _Flake(math.Random r)
    : x = r.nextDouble(),
      y0 = r.nextDouble(),
      radius = 1.2 + r.nextDouble() * 2.4,
      speed = 18 + r.nextDouble() * 34,
      drift = 6 + r.nextDouble() * 16,
      freq = .25 + r.nextDouble() * .55,
      phase = r.nextDouble() * math.pi * 2,
      alpha = .55 + r.nextDouble() * .45;
  final double x, y0, radius, speed, drift, freq, phase, alpha;
}

/// Paints the flakes for [time] seconds; stable per [seed].
class SnowPainter extends CustomPainter {
  SnowPainter({required this.time, this.seed = 7, this.reduceMotion = false}) : super(repaint: time);
  final ValueListenable<double> time;
  final int seed;
  final bool reduceMotion;

  List<_Flake>? _flakes;
  Size? _forSize;

  /// Number of flakes for a box of [size].
  static int flakeCount(Size size, {bool reduceMotion = false}) {
    if (reduceMotion) return SnowField.reducedFlakes;
    final n = (size.width * size.height / 9000).round();
    return n.clamp(SnowField.minFlakes, SnowField.maxFlakes);
  }

  static const _outline = Color(0x667E97AB);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (_flakes == null || _forSize != size) {
      final r = math.Random(seed);
      _flakes = [for (var i = 0; i < flakeCount(size, reduceMotion: reduceMotion); i++) _Flake(r)];
      _forSize = size;
    }
    final t = time.value;
    final slow = reduceMotion ? .4 : 1.0;
    final fill = Paint()..isAntiAlias = true;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = _outline;
    final h = size.height + 12;
    for (final f in _flakes!) {
      final y = (f.y0 * h + t * f.speed * slow) % h - 6;
      final x = f.x * size.width + math.sin(t * f.freq * slow + f.phase) * f.drift;
      final o = Offset(x, y);
      fill.color = Colors.white.withValues(alpha: f.alpha);
      canvas.drawCircle(o, f.radius, fill);
      canvas.drawCircle(o, f.radius, stroke);
    }
  }

  @override
  bool shouldRepaint(SnowPainter old) => old.seed != seed || old.reduceMotion != reduceMotion;
}
