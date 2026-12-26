/// «وضع الخصوصية»: keeps gold_core's [NumMask] in step with
/// [numbersMaskedProvider] for the whole app.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_core/gold_core.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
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
String get maskedExportNote => tr('التصدير والمشاركة موقّفة — الأرقام مخفية');

/// Free text that may carry stored numbers (activity log lines, the note of
/// an exchange purchase): every number except a karat («عيار 21») becomes
/// [NumMask.text] while hidden.
String maskDigits(String text) =>
    NumMask.on ? text.replaceAll(RegExp(r'(?<!عيار )(?<![0-9٠-٩.,٫])[+\-−]?[0-9٠-٩][0-9٠-٩.,٫]*'), NumMask.text) : text;

/// [NumMask.text] while numbers are hidden, else [shown] (for numbers that
/// do not go through a gold_core formatter).
String masked(String shown) => NumMask.on ? NumMask.text : shown;

/// What the developer sees in place of any business list while hidden.
String get hiddenDataText => tr('البيانات مخفية — صاحب المحل ما سمح بعرضها');

/// Toast / refusal for a write from the developer while hidden.
String get maskedWriteText => tr('مخفي بطلب صاحب المحل');

/// Lists (sales, purchases, customers, debts, expenses, activity…) are
/// replaced by [HiddenDataCard] while the numbers are hidden: the developer
/// must not learn what was sold or how many operations exist.
bool get listsHidden => NumMask.on;

/// One calm card (same `.card` style) standing in for a whole list: no row
/// count, no names, no notes.
class HiddenDataCard extends StatelessWidget {
  const HiddenDataCard({super.key = const ValueKey('hiddenData'), this.margin, this.plain = false});
  final EdgeInsetsGeometry? margin;

  /// Inside a card that already has its frame (title kept): no own border.
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      container: true,
      label: hiddenDataText,
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        margin: plain ? EdgeInsets.zero : margin ?? const EdgeInsets.only(bottom: 16),
        padding: plain ? const EdgeInsets.symmetric(vertical: 8) : const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: plain
            ? null
            : BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.line, width: .5),
              ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.visibility_off_outlined, size: 20, color: c.label),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                hiddenDataText,
                textAlign: TextAlign.center,
                style: TextStyle(color: c.label, fontSize: 14, height: 1.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// True (after a short toast «مخفي بطلب صاحب المحل») when a save must not
/// happen because the developer is looking at hidden data. The data layer
/// refuses such writes too; this only answers before the form's own checks.
bool refuseHiddenWrite(BuildContext context) {
  if (!NumMask.on) return false;
  final m = ScaffoldMessenger.maybeOf(context);
  m
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(maskedWriteText, textAlign: TextAlign.center),
        duration: const Duration(milliseconds: 2200),
        shape: const StadiumBorder(),
      ),
    );
  return true;
}
