import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/slide_transitions.dart';

/// Branch container for the app shell: keeps every tab alive (like the default
/// indexed stack) and slides between them. The new tab enters from the side it
/// sits on in the tab bar (RTL-aware) while the old one shifts
/// [kSlideParallax] of the width the other way.
class SlidingBranchContainer extends StatefulWidget {
  const SlidingBranchContainer({super.key, required this.currentIndex, required this.children});
  final int currentIndex;
  final List<Widget> children;

  @override
  State<SlidingBranchContainer> createState() => _SlidingBranchContainerState();
}

class _SlidingBranchContainerState extends State<SlidingBranchContainer> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: kSlideDuration, value: 1)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && _from != null && mounted) setState(() => _from = null);
    });

  /// Tab being left while the animation runs.
  int? _from;

  /// Side the new tab enters from: +1 = from the right, -1 = from the left.
  double _enterSide = 1;

  @override
  void didUpdateWidget(SlidingBranchContainer old) {
    super.didUpdateWidget(old);
    if (old.currentIndex == widget.currentIndex) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _from = null;
      _anim.value = 1;
      return;
    }
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // Higher branch index sits further along the reading direction:
    // to the left in RTL, to the right in LTR.
    final toLeft = (widget.currentIndex > old.currentIndex) == rtl;
    _enterSide = toLeft ? -1 : 1;
    _from = old.currentIndex;
    _anim.forward(from: 0);
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  Widget _item(int i, Color bg) {
    final active = i == widget.currentIndex;
    final leaving = !active && i == _from;
    return KeyedSubtree(
      key: ValueKey<int>(i),
      child: Offstage(
        offstage: !(active || leaving),
        child: TickerMode(
          enabled: active,
          child: IgnorePointer(
            ignoring: leaving,
            child: AnimatedBuilder(
              animation: _anim,
              builder: (context, child) {
                final t = kSlideCurve.transform(_anim.value);
                final dx = _from == null
                    ? 0.0
                    : active
                    ? _enterSide * (1 - t)
                    : leaving
                    ? -_enterSide * kSlideParallax * t
                    : 0.0;
                return FractionalTranslation(translation: Offset(dx, 0), child: child);
              },
              child: ColoredBox(color: bg, child: widget.children[i]),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final n = widget.children.length;
    final cur = widget.currentIndex;
    // Paint order: hidden tabs, then the leaving tab, then the active one on top.
    final order = [
      for (var i = 0; i < n; i++)
        if (i != cur && i != _from) i,
      if (_from != null && _from != cur && _from! < n) _from!,
      cur,
    ];
    return ClipRect(
      child: Stack(fit: StackFit.expand, children: [for (final i in order) _item(i, bg)]),
    );
  }
}

/// Tab a horizontal swipe lands on, or null at the end of the bar.
///
/// The tab content follows the finger like a page view: a swipe to the right
/// pulls in the tab that sits to the LEFT of the current one in the tab bar
/// (it slides in from the left), a swipe to the left pulls in the tab on the
/// RIGHT. In RTL the bar runs right-to-left (index 0 on the right), so a swipe
/// to the right moves to the next index; in LTR to the previous one. This
/// matches [SlidingBranchContainer], where a tab enters from its bar side.
int? swipeTarget({required int selected, required int count, required bool fingerToRight, required bool rtl}) {
  final target = selected + (fingerToRight == rtl ? 1 : -1);
  return target >= 0 && target < count ? target : null;
}

/// Horizontal swipe on a tab page. Inner horizontal scrollers, sliders and
/// text fields win the gesture arena first (they are deeper in the tree), so
/// this only fires for a clear, mostly horizontal swipe on plain content.
class TabSwipe extends StatefulWidget {
  const TabSwipe({super.key, required this.onSwipe, required this.enabled, required this.child});

  /// Called with `true` when the finger moved to the right, `false` to the left.
  final ValueChanged<bool> onSwipe;

  /// Checked when the swipe ends (e.g. false while a sub page is pushed).
  final bool Function() enabled;
  final Widget child;

  @override
  State<TabSwipe> createState() => _TabSwipeState();
}

class _TabSwipeState extends State<TabSwipe> {
  static const _minDistance = 60.0, _flingVelocity = 700.0, _flingDistance = 30.0;
  Offset? _start, _last;

  void _end(DragEndDetails d) {
    final start = _start, last = _last;
    _start = _last = null;
    if (start == null || last == null || !widget.enabled()) return;
    final dx = last.dx - start.dx, dy = (last.dy - start.dy).abs();
    if (dx.abs() < dy * 1.5) return; // not mostly horizontal
    final v = d.primaryVelocity ?? 0;
    final far = dx.abs() > _minDistance;
    final fling = v.abs() > _flingVelocity && dx.abs() > _flingDistance && v.sign == dx.sign;
    if (far || fling) widget.onSwipe(dx > 0);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onHorizontalDragStart: (d) => _start = _last = d.globalPosition,
    onHorizontalDragUpdate: (d) => _last = d.globalPosition,
    onHorizontalDragEnd: _end,
    onHorizontalDragCancel: () => _start = _last = null,
    child: widget.child,
  );
}
