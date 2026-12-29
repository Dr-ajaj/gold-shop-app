import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;

/// The Saudi base app's text, a step smaller and calmer, as Dar Dahab reads
/// (owner, 2026-12-30). Every text keeps its own size times this one factor,
/// so the sizes keep their ratios; the phone's own text size still applies
/// on top. Dar Dahab (and every Syrian base app) stays at 1.
const saudiTextScale = 0.92;

/// The factor of this app: [saudiTextScale] on the Saudi base, else 1.
double get appTextScale => HomeShop.saudi ? saudiTextScale : 1;

/// Puts [appTextScale] on the [MediaQuery] text scaler below it.
class AppTextScale extends StatelessWidget {
  const AppTextScale({super.key, required this.child, this.factor});
  final Widget child;

  /// Overrides [appTextScale] (tests).
  final double? factor;

  @override
  Widget build(BuildContext context) {
    final f = factor ?? appTextScale;
    if (f == 1) return child;
    final mq = MediaQuery.of(context);
    return MediaQuery(data: mq.copyWith(textScaler: _Times(mq.textScaler, f)), child: child);
  }
}

/// [base] (the phone's own text size) times [factor].
class _Times extends TextScaler {
  const _Times(this.base, this.factor);
  final TextScaler base;
  final double factor;

  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * factor;

  @override
  bool operator ==(Object other) => other is _Times && other.base == base && other.factor == factor;

  @override
  int get hashCode => Object.hash(base, factor);
}
