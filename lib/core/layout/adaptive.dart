/// Desktop (Windows / macOS / wide windows) layout helpers.
///
/// Everything below [desktopBreakpoint] keeps the phone / tablet layout
/// untouched; from it on the shell shows a side panel, pages use wider
/// multi-column layouts and sheets open as centred dialogs.
library;

import 'package:material_ui/material_ui.dart';

import 'close_x.dart';
import 'landscape.dart';

/// Window width from which the desktop layout is used.
const desktopBreakpoint = 1000.0;

/// Max width of a desktop form dialog / sheet.
const desktopDialogWidth = 560.0;

/// Max width of reading pages (reports, settings, customers) on desktop.
const desktopPageWidth = 900.0;

/// True when the window is wide enough for the desktop layout.
bool isDesktopLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= desktopBreakpoint && !isPhoneLandscape(context);

/// Barrier colour shared with the bottom sheets.
const kSheetBarrier = Color(0x612B1F1A);

/// Opens [builder] as a centred dialog (max [maxWidth] wide, 90% high) on
/// [background]; used on desktop instead of a bottom sheet.
Future<T?> showDesktopDialog<T>(
  BuildContext context, {
  required Color background,
  required WidgetBuilder builder,
  double maxWidth = desktopDialogWidth,
  bool barrierDismissible = true,
  double closeInset = 12,
  bool closeButton = true,
}) => showDialog<T>(
  context: context,
  barrierColor: kSheetBarrier,
  barrierDismissible: barrierDismissible,
  builder: (ctx) => Dialog(
    backgroundColor: background,
    surfaceTintColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: MediaQuery.sizeOf(ctx).height * .9),
      child: closeButton ? withCloseX(ctx, builder(ctx), top: closeInset, end: closeInset) : builder(ctx),
    ),
  ),
);

/// Hover state for mouse pointers (desktop); never true on touch screens, so
/// phone rendering is unchanged.
class HoverBuilder extends StatefulWidget {
  const HoverBuilder({super.key, required this.builder, this.cursor = SystemMouseCursors.click});
  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.cursor,
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: widget.builder(context, _hover),
  );
}
