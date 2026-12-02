/// «وضع الخصوصية»: keeps gold_core's [NumMask] in step with
/// [numbersMaskedProvider] for the whole app.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/data/providers.dart';

/// Sits above every route (MaterialApp.builder). While the developer account
/// may not see the numbers, every display formatter answers ★★★; when the
/// owner's switch changes, the whole tree is rebuilt once (state kept) so no
/// screen keeps a stale value.
class NumberMaskScope extends ConsumerStatefulWidget {
  const NumberMaskScope({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<NumberMaskScope> createState() => _NumberMaskScopeState();
}

class _NumberMaskScopeState extends ConsumerState<NumberMaskScope> {
  @override
  void dispose() {
    NumMask.on = false;
    super.dispose();
  }

  /// Marks every element below dirty; they rebuild in this same build pass
  /// (descendants of the element being built may be marked).
  void _rebuildAll() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    final masked = ref.watch(numbersMaskedProvider);
    if (NumMask.on != masked) {
      // Set before the routes below build in this frame, and rebuild all of
      // them now so not one frame shows a stale value.
      NumMask.on = masked;
      _rebuildAll();
    }
    return widget.child;
  }
}

/// Export / print / share are off while the numbers are hidden.
const maskedExportNote = 'التصدير والمشاركة موقّفة — الأرقام مخفية';

/// Free text that may carry stored numbers (activity log lines, the note of
/// an exchange purchase): every number except a karat («عيار 21») becomes
/// [NumMask.text] while hidden.
String maskDigits(String text) =>
    NumMask.on ? text.replaceAll(RegExp(r'(?<!عيار )(?<![0-9٠-٩.,٫])[+\-−]?[0-9٠-٩][0-9٠-٩.,٫]*'), NumMask.text) : text;

/// [NumMask.text] while numbers are hidden, else [shown] (for numbers that
/// do not go through a gold_core formatter).
String masked(String shown) => NumMask.on ? NumMask.text : shown;
