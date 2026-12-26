import 'package:gold_core/gold_core.dart' show tr;
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/kit.dart';

/// Opens "شرح تفعيل النسخة المجانية".
Future<void> showFreeExplainer(BuildContext context) =>
    showShopSheet<void>(context, (ctx) => const FreeExplainer());

class _Step {
  const _Step({required this.caption, required this.duration, this.target, this.tap = true, this.hideFinger = false});
  final String caption;
  final Duration duration;

  /// Fingertip position inside the 196×416 screen.
  final Offset? target;
  final bool tap;
  final bool hideFinger;
}

// Home icon of the app: column 1, row 1 of the grid.
const _homeTarget = Offset(14 + 1 * 46 + 18, 44 + 1 * 66 + 18);

List<_Step> get _steps => [
  // {name}: the app's name on the phone.
  _Step(caption: tr('اضغط على أيقونة «{name}» بالشاشة الرئيسية'), duration: Duration(milliseconds: 3200), target: _homeTarget),
  _Step(caption: tr('يفتح التطبيق مباشرة ويُظهر عدد الأيام المتبقية'), duration: Duration(milliseconds: 2900), target: Offset(98, 133), tap: false),
  _Step(caption: tr('اضغط «تجديد» من داخل التطبيق'), duration: Duration(milliseconds: 3100), target: Offset(98, 319)),
  _Step(caption: tr('يفتح SideStore ويجدّد التطبيق تلقائياً'), duration: Duration(milliseconds: 3600), hideFinger: true),
  _Step(caption: tr('عدتَ إلى التطبيق: بقي 7 أيام ✓'), duration: Duration(milliseconds: 3000), hideFinger: true),
];

/// The 5-step animated explainer: a phone mock-up and a fingertip that taps
/// the app icon → app opens with days left → تجديد → SideStore refreshes
/// with a progress bar → back with باقي 7 أيام ✓. Loops until closed; has replay.
class FreeExplainer extends ConsumerStatefulWidget {
  const FreeExplainer({super.key});

  @override
  ConsumerState<FreeExplainer> createState() => _FreeExplainerState();
}

class _FreeExplainerState extends ConsumerState<FreeExplainer> {
  static const _w = 196.0, _h = 416.0;
  int _token = 0;
  int _step = 0;
  bool _fade = false;
  double _fingerOpacity = 0;
  Offset _finger = const Offset(_w / 2, _h * 1.1);
  bool _pressed = false;
  bool _renewPressed = false;
  final _ripples = <int>[];
  int _rippleSeq = 0;
  int _stepRun = 0; // restarts per-step animations (progress bar, pulse, check)
  final _timers = <Timer>[];

  @override
  void initState() {
    super.initState();
    _play(0);
  }

  @override
  void dispose() {
    _token++;
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  void _later(int tok, Duration d, VoidCallback f) {
    _timers.add(
      Timer(d, () {
        if (mounted && tok == _token) f();
      }),
    );
  }

  void _play(int start) {
    _token++;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    final tok = _token;
    var i = start;
    void go() {
      if (!mounted || tok != _token) return;
      final s = _steps[i];
      setState(() => _fade = true);
      _later(tok, const Duration(milliseconds: 300), () {
        setState(() {
          _step = i;
          _stepRun++;
          _fade = false;
          _renewPressed = false;
          if (s.hideFinger) _fingerOpacity = 0;
        });
        if (!s.hideFinger) {
          setState(() => _fingerOpacity = 1);
          _later(tok, const Duration(milliseconds: 250), () => setState(() => _finger = s.target!));
          if (s.tap) {
            _later(tok, const Duration(milliseconds: 1350), () {
              final id = _rippleSeq++;
              setState(() {
                _pressed = true;
                _ripples.add(id);
                if (i == 2) _renewPressed = true;
              });
              _later(tok, const Duration(milliseconds: 250), () => setState(() => _renewPressed = false));
              _later(tok, const Duration(milliseconds: 220), () => setState(() => _pressed = false));
              _later(tok, const Duration(milliseconds: 650), () => setState(() => _ripples.remove(id)));
            });
          }
        }
        final extra = i == _steps.length - 1 ? const Duration(milliseconds: 900) : Duration.zero;
        _later(tok, s.duration + extra, () {
          i = (i + 1) % _steps.length;
          if (i == 0) {
            setState(() {
              _fingerOpacity = 0;
              _finger = const Offset(_w / 2, _h * 1.1);
            });
          }
          go();
        });
      });
    }

    setState(() {
      _fingerOpacity = 0;
      _finger = const Offset(_w / 2, _h * 1.1);
      _ripples.clear();
    });
    go();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('شرح تفعيل النسخة المجانية')),
        Text('${_step + 1} / ${_steps.length}', key: const ValueKey('exStep'), textAlign: TextAlign.center, style: numberStyle(c, size: 12, weight: FontWeight.w500).copyWith(color: c.label)),
        const SizedBox(height: 6),
        Center(
          child: Container(
            width: _w + 16,
            height: _h + 16,
            decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(36), border: Border.all(color: const Color(0xFF2B1F1A), width: 8)),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned.fill(
                  child: AnimatedOpacity(
                    opacity: _fade ? 0 : 1,
                    duration: const Duration(milliseconds: 350),
                    child: KeyedSubtree(key: ValueKey('scr$_stepRun'), child: _screen(_step, shop.logoAsset, shop.appName)),
                  ),
                ),
                Positioned(
                  top: 7,
                  left: (_w - 62) / 2,
                  child: Container(width: 62, height: 18, decoration: BoxDecoration(color: const Color(0xFF111111), borderRadius: BorderRadius.circular(10))),
                ),
                for (final id in _ripples) _Ripple(key: ValueKey('rip$id'), at: _finger, color: c.primary),
                AnimatedPositioned(
                  key: const ValueKey('finger'),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeInOutCubic,
                  left: _finger.dx - 15,
                  top: _finger.dy - 15,
                  child: AnimatedOpacity(
                    opacity: _fingerOpacity,
                    duration: const Duration(milliseconds: 350),
                    child: AnimatedScale(
                      scale: _pressed ? .72 : 1,
                      duration: const Duration(milliseconds: 220),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF2B1F1A).withValues(alpha: _pressed ? .5 : .3),
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 3))],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 48,
          child: Center(child: Text(_steps[_step].caption.replaceAll('{name}', shop.appName), key: const ValueKey('exCaption'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < _steps.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                width: i == _step ? 20 : 7,
                height: 7,
                decoration: BoxDecoration(color: i == _step ? c.primary : c.line, borderRadius: BorderRadius.circular(999)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: PillButton(tr('إعادة من الأول'), key: const ValueKey('exReplay'), kind: BtnKind.ghost, onPressed: () => _play(0))),
            const SizedBox(width: 10),
            Expanded(child: PillButton(tr('تمام'), key: const ValueKey('exClose'), onPressed: () => Navigator.pop(context))),
          ],
        ),
      ],
    );
  }

  Widget _screen(int i, String logoAsset, String name) => switch (i) {
    0 => _HomeScreen(logoAsset: logoAsset, name: name),
    1 => _AppScreen(logoAsset: logoAsset, badge: tr('مجانية · باقي 2 يوم'), pulse: true),
    2 => _AppScreen(logoAsset: logoAsset, badge: tr('مجانية · باقي 2 يوم'), renew: true, renewPressed: _renewPressed),
    3 => _SideStoreScreen(name: name),
    _ => _DoneScreen(logoAsset: logoAsset),
  };
}

class _Ripple extends StatelessWidget {
  const _Ripple({super.key, required this.at, required this.color});
  final Offset at;
  final Color color;

  @override
  Widget build(BuildContext context) => Positioned(
    left: at.dx - 10,
    top: at.dy - 10,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOut,
      builder: (_, t, _) => Opacity(
        opacity: 1 - t,
        child: Transform.scale(
          scale: 1 + 2.2 * t,
          child: Container(width: 20, height: 20, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: color, width: 2))),
        ),
      ),
    ),
  );
}

Widget _logo(String asset, {double w = 110}) => SizedBox(
  width: w,
  height: w * .72,
  child: Image.asset(asset, fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.diamond_outlined, color: const Color(0xFFC9A44A), size: w * .5)),
);

class _HomeScreen extends StatelessWidget {
  const _HomeScreen({required this.logoAsset, required this.name});
  final String name;
  final String logoAsset;

  static List<(Color?, String)> get _apps => [
    (Color(0xFF6F8F6B), tr('الصور')),
    (Color(0xFF5A6F8F), tr('الطقس')),
    (Color(0xFF8F6B5A), tr('الملاحظات')),
    (Color(0xFF7A6A8F), tr('الساعة')),
    (Color(0xFF8F8A5A), tr('الخرائط')),
    (null, ''), // this app
    (Color(0xFF5A8F86), tr('الحاسبة')),
    (Color(0xFF8F5A6F), tr('الموسيقى')),
    (Color(0xFF4B3A86), 'SideStore'),
    (Color(0xFF6B7A8F), tr('الإعدادات')),
    (Color(0xFF8F7A5A), tr('الكاميرا')),
    (Color(0xFF5A7F8F), tr('التقويم')),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF3A2A24),
      child: Stack(
        children: [
          for (var i = 0; i < _apps.length; i++) ...[
            Positioned(
              left: 14.0 + (i % 4) * 46,
              top: 44.0 + (i ~/ 4) * 66,
              child: Container(
                width: 36,
                height: 36,
                padding: _apps[i].$1 == null ? const EdgeInsets.all(4) : null,
                decoration: BoxDecoration(color: _apps[i].$1 ?? const Color(0xFFF7F3ED), borderRadius: BorderRadius.circular(10)),
                child: _apps[i].$1 == null ? Image.asset(logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => const SizedBox()) : null,
              ),
            ),
            Positioned(
              left: 14.0 + (i % 4) * 46 - 8,
              top: 44.0 + (i ~/ 4) * 66 + 40,
              width: 52,
              child: Text(_apps[i].$1 == null ? name : _apps[i].$2, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontSize: 7.5, color: Color(0xFFF3ECE2))),
            ),
          ],
          Positioned(left: 10, right: 10, bottom: 10, height: 54, child: DecoratedBox(decoration: BoxDecoration(color: const Color(0x29F7F3ED), borderRadius: BorderRadius.circular(18)))),
        ],
      ),
    );
  }
}

class _AppScreen extends StatelessWidget {
  const _AppScreen({required this.logoAsset, required this.badge, this.pulse = false, this.renew = false, this.renewPressed = false});
  final String logoAsset;
  final String badge;
  final bool pulse;
  final bool renew;
  final bool renewPressed;

  @override
  Widget build(BuildContext context) {
    Widget line(double w) => Container(
      height: 34,
      width: w,
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(color: const Color(0xFFFCFAF7), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFD6CBBE), width: .5)),
    );
    return Container(
      color: const Color(0xFFF7F3ED),
      padding: const EdgeInsets.fromLTRB(12, 34, 12, 0),
      child: Stack(
        children: [
          Column(
            children: [
              Center(child: _logo(logoAsset)),
              _Pulse(enabled: pulse, child: Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFEAE2D7), borderRadius: BorderRadius.circular(999), border: Border.all(color: const Color(0xFFD6CBBE), width: .5)),
                child: Text(badge, style: const TextStyle(fontSize: 11, color: Color(0xFF4A332C), fontWeight: FontWeight.w700)),
              )),
              line(double.infinity),
              if (!renew) line(double.infinity),
              Align(alignment: Alignment.centerRight, child: line(130)),
            ],
          ),
          if (renew)
            Positioned(
              left: 19,
              right: 19,
              top: 300 - 34,
              height: 38,
              child: AnimatedScale(
                scale: renewPressed ? .94 : 1,
                duration: const Duration(milliseconds: 150),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: renewPressed ? const Color(0xFFB38F3C) : const Color(0xFFC9A44A), borderRadius: BorderRadius.circular(999)),
                  child: Text(tr('تجديد'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: Color(0xFF2B1F1A))),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Two gentle pulses of the badge.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _c.repeat(reverse: true, count: 4);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: Tween(begin: 1.0, end: 1.12).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)), child: widget.child);
}

class _SideStoreScreen extends StatefulWidget {
  const _SideStoreScreen({required this.name});
  final String name;
  @override
  State<_SideStoreScreen> createState() => _SideStoreScreenState();
}

class _SideStoreScreenState extends State<_SideStoreScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _bar = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  bool _done = false;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    Timer(const Duration(milliseconds: 150), () {
      if (mounted) _bar.forward();
    });
    _t = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF2F0F7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 84,
            color: const Color(0xFF4B3A86),
            padding: const EdgeInsets.fromLTRB(14, 38, 14, 0),
            child: const Text('SideStore', textDirection: TextDirection.ltr, style: TextStyle(fontFamily: AppFonts.numbers, color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15)),
          ),
          Container(
            margin: const EdgeInsets.all(10).copyWith(top: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFFF7F3ED), borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.diamond_outlined, size: 20, color: Color(0xFFB38F3C))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF222222))),
                      Text(_done ? tr('تم ✓') : tr('جارٍ التحديث…'), style: const TextStyle(fontSize: 10, color: Color(0xFF666666))),
                      const SizedBox(height: 6),
                      AnimatedBuilder(
                        animation: _bar,
                        builder: (_, _) => ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(value: _bar.value, minHeight: 6, backgroundColor: const Color(0xFFE2DEF0), color: const Color(0xFF4B3A86)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DoneScreen extends StatelessWidget {
  const _DoneScreen({required this.logoAsset});
  final String logoAsset;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF7F3ED),
      padding: const EdgeInsets.only(top: 34),
      child: Column(
        children: [
          _logo(logoAsset),
          const SizedBox(height: 34),
          Text(tr('باقي 7 أيام'), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 20, color: Color(0xFF4A332C), fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 500),
            curve: Curves.elasticOut,
            builder: (_, t, child) => Transform.scale(scale: t, child: child),
            child: Container(
              width: 62,
              height: 62,
              alignment: Alignment.center,
              decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF4D6B2A)),
              child: const Icon(Icons.check, color: Colors.white, size: 36),
            ),
          ),
        ],
      ),
    );
  }
}
