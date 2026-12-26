import 'package:gold_core/gold_core.dart' show tr;
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

/// Saudi app: closing a window whose text fields were changed (tap outside,
/// ✕, back) asks first. Buttons that pop the window themselves are not asked.
class DiscardGuard extends StatefulWidget {
  const DiscardGuard({super.key, required this.child});
  final Widget child;

  @override
  State<DiscardGuard> createState() => _DiscardGuardState();
}

class _DiscardGuardState extends State<DiscardGuard> {
  /// Text of each field when the window opened.
  final _initial = <TextEditingController, String>{};
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fields((c) => _initial[c] = c.text);
    });
  }

  void _fields(void Function(TextEditingController) f) {
    void visit(Element e) {
      final w = e.widget;
      if (w is EditableText && !w.readOnly) f(w.controller);
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
  }

  bool get _dirty {
    var dirty = false;
    _fields((c) => dirty = dirty || c.text != (_initial[c] ?? ''));
    return dirty;
  }

  Future<void> _close() async {
    if (_asking) return;
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (_dirty) {
      _asking = true;
      final discard = await confirmDialog(context, title: tr('تجاهل التغييرات؟'), message: '', confirmLabel: tr('تجاهل'), danger: true);
      _asking = false;
      if (!discard) return;
    }
    if (route?.isActive ?? false) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => !isSaudiMode(context)
      ? widget.child
      : PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _close();
          },
          child: widget.child,
        );
}
