import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';

import '../../data/showcase.dart';
import 'adaptive.dart';

/// Desktop host of an inline form: while [provider] holds a request, the form
/// built by [builder] is shown in a centred dialog (max [desktopDialogWidth]).
/// The dialog closes when the form closes itself (provider back to null);
/// if the dialog is closed any other way, [onDismiss] closes the form.
class DesktopFormDialogHost<T extends Object> extends ConsumerStatefulWidget {
  const DesktopFormDialogHost({super.key, required this.provider, required this.builder, required this.onDismiss});
  final ProviderListenable<T?> provider;
  final Widget Function(BuildContext context, T request) builder;
  final void Function(WidgetRef ref) onDismiss;

  @override
  ConsumerState<DesktopFormDialogHost<T>> createState() => _DesktopFormDialogHostState<T>();
}

class _DesktopFormDialogHostState<T extends Object> extends ConsumerState<DesktopFormDialogHost<T>> {
  bool _open = false;

  Future<void> _show() async {
    if (!mounted || ref.read(widget.provider) == null) {
      _open = false;
      return;
    }
    var popped = false;
    await showDesktopDialog<void>(
      context,
      background: context.shop.bg,
      // Sample shop: a tap outside closes the form too.
      barrierDismissible: isSaudiMode(context),
      closeInset: 24,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final req = ref.watch(widget.provider);
          if (req == null) {
            if (!popped) {
              popped = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) Navigator.of(ctx).pop();
              });
            }
            return const SizedBox(height: 80);
          }
          return SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: widget.builder(ctx, req));
        },
      ),
    );
    popped = true;
    _open = false;
    if (mounted && ref.read(widget.provider) != null) widget.onDismiss(ref);
  }

  @override
  Widget build(BuildContext context) {
    final req = ref.watch(widget.provider);
    if (req != null && !_open) {
      _open = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _show());
    }
    return const SizedBox.shrink();
  }
}
