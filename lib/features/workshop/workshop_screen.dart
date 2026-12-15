/// «الورشة» tab (REFERENCE §26). The tool itself comes in step 3; until the
/// developer opens it for the shop (and it is released) the tab shows as
/// locked.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';

class WorkshopScreen extends ConsumerWidget {
  const WorkshopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(featureOpenProvider(ToolKeys.workshop));
    if (!open) {
      return const LockedToolPage(
        title: 'الورشة',
        icon: Icons.handyman_rounded,
        about: 'بتتابع فيها دهبك عند الورشات، والأجور والهالك.',
      );
    }
    return const Center(child: Text('الورشة جاية بالتحديث الجاي'));
  }
}
