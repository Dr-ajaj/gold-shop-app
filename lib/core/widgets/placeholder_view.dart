import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';

/// Temporary body for screens built by later tasks.
class PlaceholderView extends StatelessWidget {
  const PlaceholderView({super.key, required this.title, this.note = 'قريباً'});
  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineLarge),
            const SizedBox(height: 8),
            Text(note, style: TextStyle(color: c.label)),
          ],
        ),
      ),
    );
  }
}
