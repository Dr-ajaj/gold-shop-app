/// One workshop's «كشف حساب»: its moves oldest → newest with the gold and
/// wage balance after each, delete a move, edit or delete the workshop.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workshop_providers.dart';
import 'workshops_view.dart';

/// Page frame with a back link (same look as the settings sub-pages).
class ToolSubPage extends StatelessWidget {
  const ToolSubPage({super.key, required this.title, required this.child, this.backLabel});
  final String title;

  /// Null = «الورشة».
  final String? backLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        toolbarHeight: 52,
        shape: Border(bottom: BorderSide(color: c.line, width: .5)),
        leadingWidth: 120,
        leading: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.chevron_left, color: c.primaryPress),
            label: Text(backLabel ?? tr('الورشة'), style: TextStyle(color: c.primaryPress, fontWeight: FontWeight.w700)),
          ),
        ),
        title: Text(title, style: const TextStyle(fontSize: 17)),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: child)),
        ),
      ),
    );
  }
}

class WorkshopPage extends ConsumerStatefulWidget {
  const WorkshopPage({super.key, required this.workshopId});
  final String workshopId;
  @override
  ConsumerState<WorkshopPage> createState() => _WorkshopPageState();
}

class _WorkshopPageState extends ConsumerState<WorkshopPage> {
  bool _form = false;

  Future<void> _deleteWorkshop(Workshop w) async {
    final ok = await askConfirm(context, title: tr('حذف الورشة'), message: tx('هل تريد حذف «${w.name}»؟', tr('هل تريد حذف «{0}»؟', [w.name])), okText: tr('حذف'), danger: true);
    if (!ok || !mounted || refuseHiddenWrite(context)) return;
    try {
      await ref.read(workshopRepoProvider).deleteWorkshop(w.id);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
      return;
    }
    if (!mounted) return;
    showToast(context, tr('تم الحذف ✓'));
    Navigator.of(context).maybePop();
  }

  Future<void> _deleteMove(WorkshopMove m) async {
    final ok = await askConfirm(
      context,
      title: tr('حذف الحركة'),
      message: tx('هل تريد حذف «${m.kind.label}» بتاريخ ${m.date}؟ سيُعاد حساب الرصيد دونها.', tr('هل تريد حذف «{0}» تاريخ {1}؟ سيُعاد احتساب الرصيد بدونها.', [m.kind.label, m.date])),
      okText: tr('حذف'),
      danger: true,
    );
    if (!ok || !mounted || refuseHiddenWrite(context)) return;
    try {
      await ref.read(workshopRepoProvider).deleteMove(m.id);
      if (mounted) showToast(context, tr('تم الحذف ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    if (ref.watch(numbersMaskedProvider)) return ToolSubPage(title: tr('كشف حساب'), child: HiddenDataCard());
    final shops = ref.watch(workshopsProvider).value ?? const <Workshop>[];
    final w = shops.where((x) => x.id == widget.workshopId).firstOrNull;
    if (w == null) return const ToolSubPage(title: '', child: SizedBox());
    final all = ref.watch(workshopMovesProvider).value ?? const <WorkshopMove>[];
    final mine = all.where((m) => m.workshopId == w.id).toList();
    final lines = workshopStatement(mine);
    final bal = lines.isEmpty ? WorkshopBalance.zero : lines.last.after;
    return ToolSubPage(
      title: tr('كشف حساب {0}', [w.name]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text(w.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: c.text))),
                  if (w.number != null) Badge2(tr('رقم الورشة {0}', [w.number])),
                ]),
                if (w.phone != null) Kv(tx('موبايل', 'جوال'), w.phone!),
                const SizedBox(height: 8),
                StatGrid(tiles: [
                  StatTile(label: tx('ذهب عندها (غ)', 'الذهب لدى الورشة (جم)'), value: f4(bal.gold)),
                  StatTile(label: tx('أجور عليك', 'أجور مستحقة عليك'), value: wagesText(bal)),
                ]),
                const SizedBox(height: 12),
                TwoCols(
                  PillButton(
                    key: const ValueKey('wsEdit'),
                    label: tr('تعديل'),
                    kind: BtnKind.ghost,
                    small: true,
                    onPressed: () => showWorkshopForm(context, ref, editing: w),
                  ),
                  PillButton(
                    key: const ValueKey('wsDelete'),
                    label: tr('حذف الورشة'),
                    kind: BtnKind.danger,
                    small: true,
                    onPressed: () => _deleteWorkshop(w),
                  ),
                  gap: 8,
                ),
              ],
            ),
          ),
          if (!_form)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: PillButton(label: tr('+ حركة'), onPressed: () => setState(() => _form = true)),
            ),
          if (_form)
            MoveFormCard(
              workshops: shops,
              balances: {w.id: bal},
              workshopId: w.id,
              onClose: () => setState(() => _form = false),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: SmallText(tr('كشف الحساب · من الأقدم للأحدث'), size: 12, bold: true),
          ),
          if (lines.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: SmallText(tx('لا توجد حركات لهذه الورشة', 'لا توجد حركات لهذه الورشة'), size: 16)),
            ),
          for (final l in lines) _StatementTile(line: l, onDelete: () => _deleteMove(l.move)),
        ],
      ),
    );
  }
}

class _StatementTile extends StatelessWidget {
  const _StatementTile({required this.line, required this.onDelete});
  final StatementLine line;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final m = line.move;
    return Container(
      key: ValueKey('mv-${m.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line, width: .5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: Text(m.kind.label, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
            Badge2(m.karat == null ? m.date : tr('{0} · عيار {1}', [m.date, m.karat])),
          ]),
          ...switch (m.kind) {
            MoveKind.goldOut => [Kv(tx('الوزن (غ)', 'الوزن (جم)'), f4(m.weight))],
            MoveKind.workIn => [
              Kv(tx('الوزن المستلم (غ)', 'الوزن المستلم (جم)'), f4(m.weight)),
              if (m.loss != 0)
                Kv(m.lossRate != null && m.lossRate! > 0 ? tx('الذهب المكسور (غ) · ${jsNum(m.lossRate!)} لكل غرام', tr('الذهب المكسور (جم) · {0} لكل جرام', [jsNum(m.lossRate!)])) : tx('الذهب المكسور (غ)', 'الذهب المكسور (جم)'), f4(m.loss)),
              if (m.loss != 0) Kv(tx('المطلوب من الورشة (غ)', 'المطلوب من الورشة (جم)'), f4(m.weight + m.loss)),
              Kv(m.wageBasis == null ? tr('أجرة الورشة') : tr('أجرة الورشة · على {0}', [m.wageBasis!.label]), wageAmountText(m.wage, m.wageUnit)),
              if (m.amount != 0) Kv(tx('قُبضت عند الاستلام', 'دُفعت عند الاستلام'), wageAmountText(m.amount, m.wageUnit)),
            ],
            MoveKind.wagePaid => [Kv(tr('المبلغ'), wageAmountText(m.amount, m.wageUnit))],
          },
          if (m.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: SmallText(m.note, size: 12)),
          const Divider(height: 14),
          Kv(tx('المتبقي بعدها عند الورشة (غ)', 'الرصيد بعدها لدى الورشة (جم)'), f4(line.after.gold)),
          Kv(tx('بعدها أجور عليك', 'الأجور المستحقة عليك بعدها'), wagesText(line.after)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: PillButton(label: tr('حذف'), kind: BtnKind.danger, small: true, onPressed: onDelete),
            ),
          ),
        ],
      ),
    );
  }
}
