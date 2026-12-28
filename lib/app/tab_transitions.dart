import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/layout/finger_pager.dart';
import 'package:gold_shop_app/core/theme/slide_transitions.dart';

/// Saudi app: the sections move with the finger and stay alive. [places] are
/// the branches in the order of the tab bar that this person may open.
class FingerBranchContainer extends StatelessWidget {
  const FingerBranchContainer({super.key, required this.currentIndex, required this.order, required this.places, required this.onBranch, required this.canDrag, required this.children});
  final int currentIndex;
  final List<int> order;
  final Set<int> places;
  final ValueChanged<int> onBranch;
  final bool Function() canDrag;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    // Cut at the content area like [SlidingBranchContainer]: the pager's Stack
    // clips only overflow from layout, not the pages' sideways paint shift, so
    // a moving section (or a page pushed inside it) slid over the tab bar and
    // the side rail.
    return ClipRect(child: FingerPager(
      key: const ValueKey('tabSwipe'),
      index: order.indexOf(currentIndex),
      count: order.length,
      keepAll: true,
      fill: true,
      canGo: (i) => places.contains(order[i]),
      canDrag: canDrag,
      onChanged: (i) => onBranch(order[i]),
      builder: (_, i) => ColoredBox(color: bg, child: children[order[i]]),
    ));
  }
}

/// Branch container for the app shell: keeps every tab alive (like the default
/// indexed stack) and slides between them. The new tab enters from the side it
/// sits on in the tab bar (RTL-aware) while the old one shifts
/// [kSlideParallax] of the width the other way.
class SlidingBranchContainer extends StatefulWidget {
  const SlidingBranchContainer({super.key, required this.currentIndex, this.order = const [], required this.children});
  final int currentIndex;

  /// Branch indexes as they stand in the tab bar; empty = 0, 1, 2…
  final List<int> order;
  final List<Widget> children;

  @override
  State<SlidingBranchContainer> createState() => _SlidingBranchContainerState();
}

class _SlidingBranchContainerState extends State<SlidingBranchContainer> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: slideDuration, value: 1)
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
    // A later tab sits further along the reading direction: to the left in
    // RTL, to the right in LTR. The branch index is not the place in the bar
    // («الورشة» is branch 4 but stands before «الإعدادات», branch 3).
    int place(int branch) => widget.order.contains(branch) ? widget.order.indexOf(branch) : branch;
    final toLeft = (place(widget.currentIndex) > place(old.currentIndex)) == rtl;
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
              // Moved as one picture, not painted again on every frame.
              child: RepaintBoundary(child: ColoredBox(color: bg, child: widget.children[i])),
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
