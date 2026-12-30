import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/sync/app_look.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show showAppSheet;

import 'kit.dart';

/// Time the sun / moon takes for one step (the screen colours blend with it).
const lookStepDuration = Duration(milliseconds: 900);

/// The small oval button of «الشكل»: a sun over the water (فاتح), a burgundy
/// sunset (غروب), a moon and stars (ليلي). It moves from one to the next.
class LookButton extends StatefulWidget {
  const LookButton({super.key, required this.look, required this.onTap});
  final AppLook look;
  final VoidCallback onTap;

  static const size = Size(62, 30);

  @override
  State<LookButton> createState() => _LookButtonState();
}

class _LookButtonState extends State<LookButton> with TickerProviderStateMixin {
  /// 0 = فاتح, 1 = غروب, 2 = ليلي.
  late final AnimationController _t = AnimationController(vsync: this, upperBound: 2, value: widget.look.index.toDouble());

  /// The water, the stars and the slowly setting sun move for a while after
  /// the button shows or changes, then rest (no frames while nothing changes).
  late final AnimationController _life = AnimationController(vsync: this, duration: const Duration(seconds: 6))..forward();

  @override
  void didUpdateWidget(LookButton old) {
    super.didUpdateWidget(old);
    if (old.look == widget.look) return;
    final to = widget.look.index.toDouble();
    final steps = (to - _t.value).abs();
    _t.animateTo(to, duration: lookStepDuration * math.max(.6, steps), curve: Curves.easeInOutCubic);
    _life.forward(from: 0);
  }

  @override
  void dispose() {
    _t.dispose();
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'الشكل: ${widget.look.labelAr}',
    child: GestureDetector(
      key: const ValueKey('lookButton'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
        child: AnimatedBuilder(
          animation: Listenable.merge([_t, _life]),
          builder: (context, _) {
            final t = _t.value;
            return Container(
              width: LookButton.size.width,
              height: LookButton.size.height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(color: _by(t, 0xFFCFD6E0, 0xFF8E2F3A, 0xFF3B3B4A), spreadRadius: 1),
                  BoxShadow(color: _by(t, 0x558A7F90, 0x558E1F30, 0x338F9AC0), blurRadius: 8, offset: const Offset(0, 2)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: CustomPaint(size: LookButton.size, painter: _ScenePainter(t, _life.value * 6)),
              ),
            );
          },
        ),
      ),
    ),
  );
}

Color _by(double t, int light, int dusk, int night) => t <= 1
    ? Color.lerp(Color(light), Color(dusk), t.clamp(0, 1))!
    : Color.lerp(Color(dusk), Color(night), (t - 1).clamp(0, 1))!;

double _unit(double v) => v.clamp(0.0, 1.0);

double _random(int n) {
  final v = math.sin(n * 12.9898) * 43758.5453;
  return v - v.floorToDouble();
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.t, this.seconds);
  final double t;
  final double seconds;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final horizon = h * .66;

    Paint fill(Color c) => Paint()..color = c;
    Paint vertical(double y0, double y1, Color a, Color b, Color c) => Paint()
      ..shader = ui.Gradient.linear(Offset(0, y0), Offset(0, y1), [a, b, c], [0, .5, 1]);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, horizon + 1),
      vertical(0, horizon, _by(t, 0xFF788BA8, 0xFF1F0A14, 0xFF08080E), _by(t, 0xFFB3BDCD, 0xFF5C1420, 0xFF101019), _by(t, 0xFFEFEBE5, 0xFFA5392C, 0xFF1D1B26)),
    );

    // Stars.
    final stars = _unit((t - 1.35) / .6);
    if (stars > 0) {
      for (var i = 0; i < 14; i++) {
        final twinkle = .45 + .4 * math.sin(seconds * 1.7 + i * 2.3);
        canvas.drawCircle(
          Offset(_random(i + 1) * w, _random(i + 57) * .55 * h + 2),
          .55 + (i % 3) * .1,
          fill(Colors.white.withValues(alpha: _unit(stars * twinkle))),
        );
      }
    }

    // Thin clouds.
    final clouds = 1 - _unit((t - 1) / .6);
    if (clouds > 0) {
      final c = _by(t, 0xFFFFFFFF, 0xFF9C4650, 0xFF40304A);
      for (final (x, y, cw, a) in const [(.17, .50, .34, .75), (.68, .30, .26, .55), (.88, .20, .2, .35)]) {
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x * w + seconds, y * h), width: cw * w, height: h * .056),
          Paint()
            ..color = c.withValues(alpha: a * clouds * (t > .5 ? .55 : 1))
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
        );
      }
    }

    // Sun / moon, above the horizon only.
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, w, horizon));
    double? bodyX;
    var bodyColor = Colors.white;
    var bodyShine = 0.0;
    void glow(Offset at, double inner, double outer, Color c) => canvas.drawCircle(
      at,
      outer,
      Paint()..shader = ui.Gradient.radial(at, outer, [c, c.withValues(alpha: 0)], [inner / outer, 1]),
    );
    if (t <= 1.5) {
      final u = _unit(t), down = _unit((t - 1) / .5);
      final settle = t == 1 ? _unit(seconds / 3.5) * h * .05 : 0.0;
      final big = h * .2;
      final x = ui.lerpDouble(.22, .48, u)! * w;
      final y = ui.lerpDouble(ui.lerpDouble(h * .34, h * .6, u)!, horizon + big + 2, down)! + settle * (1 - down);
      final r = ui.lerpDouble(h * .14, big, u)!;
      final color = Color.lerp(Colors.white, const Color(0xFFF2B487), _unit(u * 1.2))!;
      glow(Offset(x, y), r * .6, r * 2.8, Color.lerp(Colors.white, const Color(0xFFC0503A), u)!.withValues(alpha: .75));
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..shader = ui.Gradient.linear(Offset(x, y - r), Offset(x, y + r), [color, Color.lerp(Colors.white, const Color(0xFFD9704A), u)!]),
      );
      final rays = 1 - _unit(t / .55);
      if (rays > 0) {
        final paint = Paint()
          ..color = Colors.white.withValues(alpha: rays)
          ..strokeWidth = math.max(1.1, h * .05)
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4 + t * 1.6 + seconds * .12;
          final d = Offset(math.cos(a), math.sin(a));
          canvas.drawLine(Offset(x, y) + d * (r * 1.55), Offset(x, y) + d * (r * 2.0), paint);
        }
      }
      if (y - r < horizon) {
        bodyX = x;
        bodyColor = color;
        bodyShine = _unit((horizon - (y - r)) / (2 * r));
      }
    } else {
      final v = _unit((t - 1.5) / .5);
      final r = h * .19;
      final x = ui.lerpDouble(.58, .77, v)! * w;
      final y = ui.lerpDouble(horizon + r, h * .33, v)!;
      final color = Color.lerp(const Color(0xFFE9A688), Colors.white, v)!;
      glow(Offset(x, y), r * .5, r * 2.6, color.withValues(alpha: .28));
      final moon = Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
      final bite = Path()..addOval(Rect.fromCircle(center: Offset(x - r * .48, y - r * .3), radius: r * .88));
      canvas.drawPath(Path.combine(PathOperation.difference, moon, bite), fill(color));
      if (y - r < horizon) {
        bodyX = x;
        bodyColor = color;
        bodyShine = v * .6 + .2;
      }
    }
    canvas.restore();

    // Mountains.
    final far = _by(t, 0xFFA9B5C8, 0xFF4E141F, 0xFF0F0F17);
    final near = _by(t, 0xFF8796AD, 0xFF330C15, 0xFF08080D);
    void hill(List<(double, double)> points, Color c) {
      final path = Path()..moveTo(points.first.$1 * w, horizon + 1);
      for (final (x, y) in points) {
        path.lineTo(x * w, horizon - y * h);
      }
      path
        ..lineTo(points.last.$1 * w, horizon + 1)
        ..close();
      canvas.drawPath(path, fill(c));
    }

    hill(const [(0, .05), (.08, .1), (.17, .055), (.24, .085), (.34, .03), (.46, 0)], far);
    hill(const [(0, .04), (.11, .065), (.2, .02), (.3, .03), (.38, 0)], near);
    hill(const [(.56, 0), (.68, .05), (.76, .075), (.84, .135), (.9, .095), (1, .07)], far);
    hill(const [(.62, 0), (.74, .045), (.82, .03), (.9, .06), (1, .035)], near);

    // Water.
    canvas.drawRect(
      Rect.fromLTWH(0, horizon, w, h - horizon),
      vertical(horizon, h, _by(t, 0xFFC3CAD2, 0xFF7A2423, 0xFF111119), _by(t, 0xFF8796A8, 0xFF47101A, 0xFF09090E), _by(t, 0xFF73849A, 0xFF22070D, 0xFF040407)),
    );

    // The sun's / moon's light on the water.
    if (bodyX != null) {
      for (var i = 0; i < 5; i++) {
        final y = horizon + h * .05 + i * h * .065;
        final half = w * (.035 + i * .016 + .012 * math.sin(seconds * 2.2 + i * 1.9));
        final sway = math.sin(seconds * 1.5 + i * 2.3) * w * .012;
        canvas.drawLine(
          Offset(bodyX - half + sway, y),
          Offset(bodyX + half + sway, y),
          Paint()
            ..color = bodyColor.withValues(alpha: _unit((.75 - i * .12) * _unit(bodyShine * 1.4)))
            ..strokeWidth = 1
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.t != t || old.seconds != seconds;
}

/// «مزامنة مع نظام الجهاز؟» (opened by a tap on the «الشكل» row).
Future<void> showLookSyncSheet(BuildContext context) => showAppSheet<void>(
  context,
  title: 'مزامنة مع نظام الجهاز؟',
  closeButton: false,
  builder: (ctx) {
    final on = AppLookChoice.followSystem.value;
    void pick(bool follow) {
      AppLookChoice.setFollowSystem(follow, MediaQuery.platformBrightnessOf(ctx));
      Navigator.of(ctx).pop();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text('يصبح الشكل فاتحاً أو ليلياً تلقائياً حسب جهازك.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: ctx.shop.label)),
        ),
        PillButton('نعم، مع النظام', key: const ValueKey('lookSyncOn'), kind: on ? BtnKind.primary : BtnKind.ghost, block: true, onPressed: () => pick(true)),
        const SizedBox(height: 10),
        PillButton('لا، أنا أختار', key: const ValueKey('lookSyncOff'), kind: on ? BtnKind.ghost : BtnKind.primary, block: true, onPressed: () => pick(false)),
      ],
    );
  },
);
