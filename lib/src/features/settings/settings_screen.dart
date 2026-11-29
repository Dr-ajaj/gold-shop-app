import 'package:material_ui/material_ui.dart';

import '../../widgets/placeholder_view.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => const SafeArea(child: PlaceholderView(title: 'الإعدادات'));
}
