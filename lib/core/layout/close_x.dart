/// The round ✕ in the top corner of every window of the Saudi sample
/// («حساب العرض»). Elsewhere nothing changes.
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

/// Closes the window it sits in, exactly as «إلغاء» / tapping outside does.
class CloseX extends StatelessWidget {
  const CloseX({super.key, this.onPressed});

  /// Null: pops the enclosing route.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return IconButton(
      key: const ValueKey('closeX'),
      tooltip: tr('إغلاق'),
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
      icon: const Icon(Icons.close_rounded, size: 20),
      style: IconButton.styleFrom(
        foregroundColor: c.value,
        backgroundColor: c.soft,
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(36),
        padding: EdgeInsets.zero,
        shape: CircleBorder(side: BorderSide(color: c.line, width: .5)),
      ),
    );
  }
}

/// [child] with a fixed [CloseX] over its top corner (left in Arabic) in the
/// sample shop; [child] itself anywhere else.
Widget withCloseX(BuildContext context, Widget child, {double top = 8, double end = 8}) => !isSaudiMode(context)
    ? child
    : Stack(
        children: [
          child,
          PositionedDirectional(top: top, end: end, child: const CloseX()),
        ],
      );
