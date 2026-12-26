/// «تصدير السجل»: from / to dates and the PDF / Excel buttons.
library;

import 'package:gold_shop_app/features/export/file_delivery.dart' show deliveryText;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/widgets.dart';
import '../../data/data.dart';
import '../export/export_service.dart';

class ExportCard extends ConsumerStatefulWidget {
  const ExportCard({super.key, this.initialFrom, this.onClose});
  final String? initialFrom;

  /// Shows a «إغلاق» button when given (home slot).
  final VoidCallback? onClose;

  @override
  ConsumerState<ExportCard> createState() => _ExportCardState();
}

class _ExportCardState extends ConsumerState<ExportCard> {
  late String _from = widget.initialFrom ?? '${ref.read(todayProvider).substring(0, 8)}01';
  late String _to = ref.read(todayProvider);
  ExportKind? _busy;
  ExportOutcome? _out;

  @override
  void didUpdateWidget(ExportCard old) {
    super.didUpdateWidget(old);
    if (widget.initialFrom != null && widget.initialFrom != old.initialFrom) _from = widget.initialFrom!;
  }

  Future<void> _pick(bool from) async {
    final today = DateTime.parse(ref.read(todayProvider));
    var cur = DateTime.tryParse(from ? _from : _to) ?? today;
    if (cur.isAfter(today)) cur = today;
    if (cur.isBefore(DateTime(2020))) cur = DateTime(2020);
    final d = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2020),
      lastDate: today,
      locale: Locale(Terms.english ? 'en' : 'ar'),
    );
    if (d == null) return;
    final iso = isoDate(d);
    // Keep the range ordered: moving one end past the other drags the other along.
    setState(() {
      if (from) {
        _from = iso;
        if (_to.compareTo(iso) < 0) _to = iso;
      } else {
        _to = iso;
        if (_from.compareTo(iso) > 0) _from = iso;
      }
    });
  }

  Future<void> _run(ExportKind k) async {
    setState(() {
      _busy = k;
      _out = null;
    });
    final r = await runExport(ref, k, _from, _to);
    if (mounted) {
      setState(() {
        _busy = null;
        _out = r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    // New day while open: follow it only if the date was still the old today.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev != null && _to == prev) setState(() => _to = next);
    });
    Widget field(String label, String v, bool from) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(label, style: TextStyle(fontSize: 13, color: c.label))),
          Semantics(
            button: true,
            label: '$label $v',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => _pick(from),
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.line, width: .5),
                ),
                child: Row(
                  children: [
                    Expanded(child: NumText(v, size: 15, weight: FontWeight.w500, align: TextAlign.start)),
                    Icon(Icons.calendar_today_outlined, size: 18, color: c.label),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.line, width: .5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('تصدير السجل'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [field(tr('من تاريخ'), _from, true), const SizedBox(width: 12), field(tr('إلى تاريخ'), _to, false)]),
          if (_out != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(deliveryText(_out!.message), style: TextStyle(fontSize: 13, color: _out!.ok ? c.ok : c.danger), semanticsLabel: deliveryText(_out!.message)),
            ),
          if (NumMask.on)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(maskedExportNote, key: const ValueKey('exportMasked'), style: TextStyle(fontSize: 13, color: c.label)),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: PillButton(label: 'PDF', expand: true, busy: _busy == ExportKind.pdf, onPressed: _busy == null && !NumMask.on ? () => _run(ExportKind.pdf) : null)),
              const SizedBox(width: 12),
              Expanded(child: PillButton(label: 'Excel', expand: true, busy: _busy == ExportKind.xlsx, onPressed: _busy == null && !NumMask.on ? () => _run(ExportKind.xlsx) : null)),
            ],
          ),
          if (widget.onClose != null) ...[
            const SizedBox(height: 12),
            PillButton(label: tr('إغلاق'), kind: PillKind.ghost, expand: true, onPressed: widget.onClose),
          ],
        ],
      ),
    );
  }
}
