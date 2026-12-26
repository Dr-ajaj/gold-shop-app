/// «تصدير السجل» block for the home (sales) tab.
///
/// Override `homeExportSlotProvider` with [homeExportSlotBuilder]:
/// `homeExportSlotProvider.overrideWithValue(homeExportSlotBuilder)`.
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/widgets.dart';
import '../reports/export_card.dart';

/// Collapsed «تصدير السجل» pill that opens the export card in place.
Widget homeExportSlotBuilder(BuildContext context) => const _HomeExport();

class _HomeExport extends StatefulWidget {
  const _HomeExport();
  @override
  State<_HomeExport> createState() => _HomeExportState();
}

class _HomeExportState extends State<_HomeExport> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    if (_open) return ExportCard(onClose: () => setState(() => _open = false));
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: PillButton(label: tr('تصدير السجل'), kind: PillKind.ghost, expand: true, icon: const Icon(Icons.ios_share), onPressed: () => setState(() => _open = true)),
    );
  }
}
