/// The phone held sideways (Saudi shops, switch «واجهة الجوال بالعرض»): its
/// own layout, not the desktop one. The tabs sit in a bar on the reading-start
/// side and every page is two panes that scroll on their own.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

/// Taller than this is a tablet or a desktop window, and so is anything wider
/// than [phoneLandscapeMaxWidth].
const phoneLandscapeMaxHeight = 500.0, phoneLandscapeMaxWidth = 1200.0;

/// The shop has the sideways layout. Screens watch it, so a switch pressed in
/// the hub changes an open page too.
final landscapeProvider = Provider<bool>((ref) => ref.watch(saudiModeProvider) && ref.watch(featureOpenProvider(Features.landscape)));

bool isPhoneLandscape(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  if (s.width <= s.height || s.height >= phoneLandscapeMaxHeight || s.width >= phoneLandscapeMaxWidth) return false;
  // Without a [ProviderScope] above (widget tests): the other layouts.
  return context.findAncestorWidgetOfExactType<UncontrolledProviderScope>() != null && ProviderScope.containerOf(context, listen: false).read(landscapeProvider);
}

/// Two equal panes, [start] on the reading-start side.
class LandPanes extends StatelessWidget {
  const LandPanes({super.key, required this.start, required this.end, this.endController, this.top = 12});
  final List<Widget> start, end;
  final ScrollController? endController;
  final double top;

  @override
  Widget build(BuildContext context) {
    Widget pane(List<Widget> children, EdgeInsetsDirectional p, [ScrollController? c]) => Expanded(
      child: SingleChildScrollView(
        controller: c,
        primary: false,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: p,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        pane(start, EdgeInsetsDirectional.fromSTEB(16, top, 8, 16)),
        pane(end, EdgeInsetsDirectional.fromSTEB(8, top, 16, 16), endController),
      ],
    );
  }
}
