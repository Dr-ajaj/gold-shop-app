import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/data/models/home_shop.dart' show HomeShop;

/// The Saudi base app's text factor. The 0.92 step of 2026-12-30 was taken
/// back by the owner the same day («الغي فكرة تصغير الخط»): every app reads
/// at its own size (1). Kept as one place in case a size is picked later;
/// the phone's own text size still applies.
const saudiTextScale = 1.0;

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
