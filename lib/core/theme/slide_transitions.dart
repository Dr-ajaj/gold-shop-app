import 'package:gold_shop_app/data/contracts.dart' show HomeShop;
import 'package:gold_shop_app/core/layout/finger_pager.dart';
import 'package:material_ui/material_ui.dart';

/// Shared motion for tab switches and pushed pages.
const kSlideDuration = Duration(milliseconds: 420);

/// The Saudi app moves faster (asked for on 2026-12-26).
const kSaudiSlideDuration = Duration(milliseconds: 230);
Duration get slideDuration => HomeShop.saudi ? kSaudiSlideDuration : kSlideDuration;

const kSlideCurve = Cubic(0.2, 0.8, 0.2, 1);

/// How far (fraction of the width) the page underneath shifts the other way.
const kSlideParallax = 0.3;

/// Pushed pages slide in from the reading-start side (right in RTL, left in
/// LTR); the page underneath shifts [kSlideParallax] the other way.
class StartSideSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const StartSideSlidePageTransitionsBuilder();

  @override
  Duration get transitionDuration => slideDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T>? route,
    BuildContext? context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final rtl = (context == null ? null : Directionality.maybeOf(context)) != TextDirection.ltr;
    // +1 = enters from the right.
    final from = rtl ? -1.0 : 1.0;
    // Under the finger a page moves exactly as far as the finger did.
    final curve = HomeShop.saudi && (route?.popGestureInProgress ?? false) ? Curves.linear : kSlideCurve;
    final enter = Tween<Offset>(begin: Offset(from, 0), end: Offset.zero).chain(CurveTween(curve: curve));
    final under = Tween<Offset>(
      begin: Offset.zero,
      end: Offset(-from * kSlideParallax, 0),
    ).chain(CurveTween(curve: curve));
    if (HomeShop.saudi && route != null && !route.fullscreenDialog) child = BackDrag(route: route, child: child);
    return SlideTransition(
      position: under.animate(secondaryAnimation),
      transformHitTests: false,
      child: SlideTransition(position: enter.animate(animation), child: child),
    );
  }
}

/// Every platform uses [StartSideSlidePageTransitionsBuilder].
const slidePageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: StartSideSlidePageTransitionsBuilder(),
    TargetPlatform.iOS: StartSideSlidePageTransitionsBuilder(),
    TargetPlatform.macOS: StartSideSlidePageTransitionsBuilder(),
    TargetPlatform.windows: StartSideSlidePageTransitionsBuilder(),
    TargetPlatform.linux: StartSideSlidePageTransitionsBuilder(),
    TargetPlatform.fuchsia: StartSideSlidePageTransitionsBuilder(),
  },
);
