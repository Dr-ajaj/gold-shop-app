import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/config/shop_config.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart' show AppFonts;
import 'package:gold_shop_app/data/providers.dart';

/// The shop logo painted in gold through its mask, with a highlight sweeping
/// across every 7 s and a small star twinkling at the top (prototype
/// `.gold-logo` + `.gold-wrap::after`). Static when the OS asks for reduced
/// motion. [maskAsset] defaults to the selected shop's `logo_mask.png`.
class GoldLogo extends ConsumerStatefulWidget {
  const GoldLogo({super.key, this.width = 230, this.maskAsset, this.semanticLabel, this.animate});

  final double width;
  final String? maskAsset;
  final String? semanticLabel;

  /// Force animation on/off (tests); null = follow the OS setting.
  final bool? animate;

  /// Mask aspect ratio (480 × 344).
  static const aspect = 480 / 344;

  @override
  ConsumerState<GoldLogo> createState() => _GoldLogoState();
}

class _GoldLogoState extends ConsumerState<GoldLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 7));

  /// The shop's own logo, in its own colours (`logo_gold: false`).
  bool _plain(ShopConfig shop) => !shop.logoGold && (widget.maskAsset == null || widget.maskAsset == shop.logoMaskAsset);

  bool _shouldAnimate(BuildContext context) => (widget.animate ?? !MediaQuery.disableAnimationsOf(context)) && !_plain(ref.read(shopConfigProvider));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(GoldLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (_shouldAnimate(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopConfigProvider);
    final w = widget.width, h = w / GoldLogo.aspect;
    if (_plain(shop)) {
      final image = Image.asset(shop.logoAsset, width: w, height: h, fit: BoxFit.contain, gaplessPlayback: true, semanticLabel: widget.semanticLabel ?? shop.nameAr);
      return shop.logoName ? _named(image, shop, w, h) : image;
    }
    final mask = widget.maskAsset ?? shop.logoMaskAsset;
    final image = Image.asset(mask, width: w, height: h, fit: BoxFit.contain, gaplessPlayback: true);
    return Semantics(
      image: true,
      label: widget.semanticLabel ?? shop.nameAr,
      child: ExcludeSemantics(
        child: SizedBox(
          width: w,
          height: h,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // drop-shadow(0 1px 1.5px rgba(74,51,44,.32))
                  Positioned.fill(
                    top: 1,
                    bottom: -1,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: .75, sigmaY: .75),
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.mode(Color(0x524A332C), BlendMode.srcIn),
                        child: image,
                      ),
                    ),
                  ),
                  ShaderMask(blendMode: BlendMode.srcIn, shaderCallback: _baseShader, child: image),
                  if (_bandVisible(t))
                    ShaderMask(blendMode: BlendMode.srcIn, shaderCallback: (r) => _bandShader(r, t), child: image),
                  if (t > 0 && shop.logoStar) _star(w, h, t),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The emblem with the shop's name in the lower third. The name shows once
  /// the server gave it (never an older one first); samples use their own.
  Widget _named(Widget image, ShopConfig shop, double w, double h) {
    final name = ref.watch(dataBackendProvider).demo ? shop.nameAr : ref.watch(serverShopNameProvider);
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          image,
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: h * .34,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ExcludeSemantics(
                child: Text(name, style: TextStyle(fontFamily: AppFonts.heading, fontWeight: FontWeight.w700, fontSize: h * .2, height: 1.3, color: shop.colors.primaryPress)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Base gold gradient (CSS 160deg).
  static Shader _baseShader(Rect r) {
    final (b, e) = _angle(160);
    return LinearGradient(
      begin: b,
      end: e,
      colors: const [Color(0xFF7D5C1B), Color(0xFFB48A33), Color(0xFFE8CD84), Color(0xFFC9A44A), Color(0xFF8F6C25), Color(0xFFD6B45E)],
      stops: const [0, .22, .40, .55, .78, 1],
    ).createShader(r);
  }

  /// goldShine: the band waits off to the right until 58 % of the cycle,
  /// then sweeps across to the left.
  static double _bandProgress(double t) => t <= .58 ? 0 : Curves.easeInOut.transform((t - .58) / .42);
  static bool _bandVisible(double t) => t > .58;

  /// Highlight band (CSS 105deg, 40–60 % of a 250 %-wide layer).
  static Shader _bandShader(Rect r, double t) {
    final centre = 1.5 - 2.1 * _bandProgress(t); // 150 % → −60 % of the width
    final half = .25;
    return LinearGradient(
      begin: Alignment(-1 + 2 * (centre - half), -.27),
      end: Alignment(-1 + 2 * (centre + half), .27),
      colors: const [Color(0x00FFFCE8), Color(0xF2FFFCE8), Color(0x00FFFCE8)],
      stops: const [0, .5, 1],
    ).createShader(r);
  }

  static (Alignment, Alignment) _angle(double cssDeg) {
    final a = (cssDeg - 90) * math.pi / 180;
    final dx = math.cos(a), dy = math.sin(a);
    return (Alignment(-dx, -dy), Alignment(dx, dy));
  }

  Widget _star(double w, double h, double t) {
    // twinkle keyframes: 0–70 % hidden, 78 % full, 86 % .6, 94 % gone.
    double o = 0, s = .3, rot = 0;
    if (t > .70 && t <= .78) {
      final k = (t - .70) / .08;
      o = k;
      s = .3 + .8 * k;
      rot = 15 * k;
    } else if (t > .78 && t <= .86) {
      final k = (t - .78) / .08;
      o = 1 - .4 * k;
      s = 1.1 - .3 * k;
      rot = 15 + 15 * k;
    } else if (t > .86 && t <= .94) {
      final k = (t - .86) / .08;
      o = .6 - .6 * k;
      s = .8 - .5 * k;
      rot = 30 + 10 * k;
    }
    if (o <= 0) return const SizedBox.shrink();
    return Positioned(
      left: w * .494 - 10,
      top: h * .064 - 10,
      child: Opacity(
        opacity: o.clamp(0, 1),
        child: Transform.rotate(
          angle: rot * math.pi / 180,
          child: Transform.scale(scale: s, child: const CustomPaint(size: Size(20, 20), painter: _StarPainter())),
        ),
      ),
    );
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // clip-path: polygon(50% 0,59% 41%,100% 50%,59% 59%,50% 100%,41% 59%,0 50%,41% 41%)
    final p = Path()
      ..moveTo(.5 * w, 0)
      ..lineTo(.59 * w, .41 * h)
      ..lineTo(w, .5 * h)
      ..lineTo(.59 * w, .59 * h)
      ..lineTo(.5 * w, h)
      ..lineTo(.41 * w, .59 * h)
      ..lineTo(0, .5 * h)
      ..lineTo(.41 * w, .41 * h)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xFFFFFBE6));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
