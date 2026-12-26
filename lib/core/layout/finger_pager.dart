import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
// (the same file is in gold-hub: lib/src/finger_pager.dart)
import 'package:material_ui/material_ui.dart';

/// Pages side by side that move with the finger, slow or fast, like Instagram
/// (asked for on 2026-12-26). Let go past the middle, or with a flick, and the
/// next page stays; otherwise the page comes back.
///
/// Pagers may stand inside each other: one takes a sideways drag only when it
/// has a page on that side, and otherwise leaves it to the pager around it.
class FingerPager extends StatefulWidget {
  const FingerPager({
    super.key,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.builder,
    this.canGo,
    this.canDrag,
    this.keepAll = false,
    this.fill = false,
    this.clip = false,
    this.tall = false,
    this.enabled = true,
    this.gap = 0,
  });

  /// Place of the open page, 0..[count] - 1, in reading order.
  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final Widget Function(BuildContext context, int place) builder;

  /// Places a swipe may open (null = all); the others are passed over.
  final bool Function(int place)? canGo;

  /// Asked when a drag starts: false leaves the touch alone.
  final bool Function()? canDrag;

  /// Keeps every page alive (the app's sections); otherwise only the open one
  /// and, while it moves, the one beside it are built.
  final bool keepAll;

  /// Fills its box (a section); otherwise as high as its pages (inside a list).
  final bool fill;

  /// Cut at its own edges (inside a card).
  final bool clip;

  /// In a scrolling page: the space under a short list also takes the finger.
  final bool tall;

  /// False: a plain switch between pages, no drag and no motion.
  final bool enabled;

  /// Space between two pages while they move.
  final double gap;

  static const flick = 280.0;
  static const _spring = SpringDescription(mass: 1, stiffness: 420, damping: 41);

  @override
  State<FingerPager> createState() => _FingerPagerState();
}

class _FingerPagerState extends State<FingerPager> with SingleTickerProviderStateMixin {
  /// How far [_base] stands from its place, in page widths; + = to the right.
  late final _shift = AnimationController.unbounded(vsync: this)..addStatusListener(_onStatus);
  int _base = 0;
  int _target = 0;

  /// The page beside [_base] and its side: -1 left, 1 right.
  int? _other;
  double _side = 1;
  bool _dragging = false;

  /// Touched again while still moving here: another flick the same way wants
  /// the page after it.
  int? _caught, _after;

  @override
  void initState() {
    super.initState();
    _base = _target = widget.index;
  }

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  /// The place next to [from] on [side]; Arabic reads to the left.
  int? _beside(int from, double side) {
    final step = (side < 0) == _rtl ? 1 : -1;
    for (var i = from + step; i >= 0 && i < widget.count; i += step) {
      if (widget.canGo?.call(i) ?? true) return i;
    }
    return null;
  }

  bool _accepts(bool toRight) {
    if (!widget.enabled || !(widget.canDrag?.call() ?? true)) return false;
    return _shift.value != 0 || _beside(_base, toRight ? -1 : 1) != null;
  }

  void _start(DragStartDetails _) {
    _caught = _shift.isAnimating && _target == _other ? _target : null;
    _after = null;
    _shift.stop();
    _dragging = true;
  }

  void _move(DragUpdateDetails d) {
    final width = context.size!.width + widget.gap;
    var s = _shift.value + d.delta.dx / width;
    // A whole page passed: go on from there.
    if (_other != null && s * -_side >= 1) {
      setState(() {
        _base = _other!;
        _other = null;
      });
      s += _side;
    }
    if (s != 0) {
      final side = s > 0 ? -1.0 : 1.0;
      if (_other == null || side != _side) {
        final o = _beside(_base, side);
        if (o != _other || side != _side) {
          setState(() {
            _other = o;
            _side = side;
          });
        }
      }
      // Nothing on that side: it stays where it is.
      if (_other == null) s = 0;
    }
    _shift.value = s;
  }

  void _end(double velocity) {
    _dragging = false;
    final s = _shift.value;
    if (_other == null || s == 0) {
      _settled();
      if (_base != _target) widget.onChanged(_target = _base);
      return;
    }
    final go = velocity.abs() >= FingerPager.flick ? velocity * s > 0 : s.abs() > .5;
    final to = go ? _other! : _base;
    if (go && to == _caught && velocity.abs() >= FingerPager.flick) _after = _beside(to, _side);
    if (to != _target) {
      _target = to;
      widget.onChanged(to);
      // Refused (a locked page): back to the open one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_dragging && widget.index != _target) _goTo(widget.index);
      });
    }
    _shift.animateWith(SpringSimulation(FingerPager._spring, s, go ? -_side : 0, velocity / (context.size!.width + widget.gap), tolerance: const Tolerance(distance: .002, velocity: .05), snapToEnd: true));
  }

  void _onStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed && !_dragging) _settled();
  }

  /// The motion ended: one page is left.
  void _settled() {
    if (!mounted) return;
    setState(() {
      if (_other != null && _shift.value.abs() > .5) _base = _other!;
      _other = null;
    });
    _shift.value = 0;
    final after = _after;
    _after = null;
    if (after != null) {
      _goTo(after);
      widget.onChanged(after);
    }
  }

  /// A tapped tab: the page comes in from the side it stands on.
  void _goTo(int place) {
    _target = place;
    if (_other != null && _shift.value.abs() > .5) {
      _base = _other!;
      _shift.value += _side;
      _other = null;
    }
    if (place != _base) {
      _side = (place > _base) == _rtl ? -1 : 1;
      if (_shift.value * _side > 0) _shift.value = 0;
      _other = place;
    }
    _shift.animateTo(place == _base ? 0 : -_side, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  @override
  void didUpdateWidget(FingerPager old) {
    super.didUpdateWidget(old);
    if (widget.index == _target) return;
    if (!widget.enabled || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _shift.stop();
      _base = _target = widget.index;
      _other = null;
      _shift.value = 0;
      return;
    }
    _goTo(widget.index);
  }

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  Widget _page(BuildContext context, int place) {
    final shown = place == _base || place == _other;
    final page = AnimatedBuilder(
      animation: _shift,
      builder: (context, child) {
        final s = _shift.value.clamp(-1.0, 1.0);
        final dx = place == _base ? s : s + _side;
        return _Shifted(dx: shown ? dx : 0, gap: widget.gap, child: child!);
      },
      // Moved as one picture, not painted again on every frame.
      child: RepaintBoundary(child: widget.builder(context, place)),
    );
    return KeyedSubtree(
      key: ValueKey<int>(place),
      child: !widget.keepAll
          ? page
          : Offstage(
              offstage: !shown,
              child: TickerMode(
                enabled: shown,
                child: IgnorePointer(ignoring: place != _target, child: page),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final places = widget.keepAll ? [for (var i = 0; i < widget.count; i++) i] : [math.min(_base, widget.count - 1), if (_other != null && _other! < widget.count) _other!];
    final stack = Stack(
      fit: widget.fill ? StackFit.expand : StackFit.passthrough,
      clipBehavior: widget.fill ? Clip.hardEdge : Clip.none,
      alignment: Alignment.topCenter,
      children: [for (final i in places) _page(context, i)],
    );
    if (!widget.enabled) return stack;
    final area = !widget.tall
        ? stack
        : ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, MediaQuery.sizeOf(context).height - 420),
            ),
            child: stack,
          );
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        SideDragRecognizer: GestureRecognizerFactoryWithHandlers<SideDragRecognizer>(
          () => SideDragRecognizer(debugOwner: this),
          (r) => r
            ..accepts = _accepts
            ..onStart = _start
            ..onUpdate = _move
            ..onEnd = ((d) => _end(d.primaryVelocity ?? 0))
            ..onCancel = (() {
              if (_dragging) _end(0);
            }),
        ),
      },
      child: widget.clip ? ClipRect(child: area) : area,
    );
  }
}

/// Moves its child sideways by [dx] of its own width, plus the gap.
class _Shifted extends StatelessWidget {
  const _Shifted({required this.dx, required this.gap, required this.child});
  final double dx, gap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Transform.translate(
    offset: Offset(dx * gap, 0),
    child: FractionalTranslation(translation: Offset(dx, 0), child: child),
  );
}

/// A sideways drag that asks which way it goes before it takes the touch, so
/// that a pager (or page) without anything on that side leaves it to the one
/// around it.
class SideDragRecognizer extends HorizontalDragGestureRecognizer {
  SideDragRecognizer({super.debugOwner}) : super(supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus, PointerDeviceKind.unknown});

  bool Function(bool toRight)? accepts;

  @override
  bool hasSufficientGlobalDistanceToAccept(PointerDeviceKind pointerDeviceKind, double? deviceTouchSlop) =>
      super.hasSufficientGlobalDistanceToAccept(pointerDeviceKind, deviceTouchSlop) && (accepts?.call(globalDistanceMoved > 0) ?? true);
}

/// A page opened over another one goes back with the finger, the way it came
/// in. A page that has to ask first («تجاهل التغييرات؟») asks instead.
class BackDrag extends StatefulWidget {
  const BackDrag({super.key, required this.route, required this.child});
  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<BackDrag> createState() => _BackDragState();
}

class _BackDragState extends State<BackDrag> {
  bool _moving = false;
  NavigatorState? _nav;

  // ignore: invalid_use_of_protected_member
  AnimationController get _c => widget.route.controller!;

  /// Pages come in from the left in Arabic, so they leave to the left.
  double get _out => Directionality.of(context) == TextDirection.rtl ? -1 : 1;

  bool _accepts(bool toRight) => (toRight ? 1 : -1) == _out && !widget.route.isFirst && widget.route.isCurrent && !_moving;

  void _start(DragStartDetails _) {
    if (!widget.route.popGestureEnabled) return;
    _moving = true;
    _nav = widget.route.navigator!..didStartUserGesture();
  }

  void _update(DragUpdateDetails d) {
    if (_moving) _c.value -= d.delta.dx * _out / context.size!.width;
  }

  void _end(double velocity) {
    final v = velocity * _out;
    if (!_moving) {
      if (v >= FingerPager.flick) widget.route.navigator?.maybePop();
      return;
    }
    final nav = _nav!;
    void done() {
      _moving = false;
      nav.didStopUserGesture();
    }

    const quick = Duration(milliseconds: 220);
    final back = v.abs() >= FingerPager.flick ? v > 0 : _c.value < .5;
    if (!back) {
      _c.animateTo(1, duration: quick, curve: Curves.easeOutCubic).whenCompleteOrCancel(done);
      return;
    }
    final c = _c;
    nav.pop();
    if (c.isAnimating) {
      c.animateBack(0, duration: quick, curve: Curves.easeOutCubic).whenCompleteOrCancel(done);
    } else {
      done();
    }
  }

  @override
  void dispose() {
    if (_moving) {
      final nav = _nav!;
      _moving = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (nav.mounted) nav.didStopUserGesture();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    gestures: {
      SideDragRecognizer: GestureRecognizerFactoryWithHandlers<SideDragRecognizer>(
        () => SideDragRecognizer(debugOwner: this),
        (r) => r
          ..accepts = _accepts
          ..onStart = _start
          ..onUpdate = _update
          ..onEnd = ((d) => _end(d.primaryVelocity ?? 0))
          ..onCancel = (() {
            if (_moving) _end(0);
          }),
      ),
    },
    child: widget.child,
  );
}
