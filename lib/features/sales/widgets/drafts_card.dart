/// «المسودات» card above the list of sales (Saudi shops and the showcase).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../sale_drafts.dart';
import '../sales_providers.dart';
import 'ui.dart';

class DraftsCard extends ConsumerWidget {
  const DraftsCard({super.key, required this.onOpened});

  /// Called after a draft is opened in the form (phones scroll to it).
  final VoidCallback onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(draftsEnabledProvider) || ref.watch(numbersMaskedProvider)) return const SizedBox.shrink();
    if (!ref.watch(currentRoleProvider.select((r) => r?.canAddSales ?? false))) return const SizedBox.shrink();
    final drafts = ref.watch(saleDraftsProvider);
    final openId = ref.watch(saleFormProvider)?.draft?.id;
    void open(SaleDraft d, {required bool issue}) {
      ref.read(saleFormProvider.notifier).open(SaleFormRequest.draft(d, issue: issue));
      onOpened();
    }

    return GCard(
      key: const ValueKey('draftsCard'),
      semanticsLabel: 'المسودات',
      title: 'المسودات',
      trailing: drafts.isEmpty ? null : Badge2('${drafts.length}', key: const ValueKey('draftsCount')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (drafts.isEmpty) const SmallText('لا توجد مسودات. يمكنك حفظ أي عملية بيع كمسودة وإكمالها لاحقًا.'),
          for (final (i, d) in drafts.indexed) ...[
            if (i > 0) Divider(height: 24, thickness: .5, color: context.shop.line),
            _DraftRow(
              key: ValueKey('draft_${d.id}'),
              draft: d,
              // The open form holds this draft: finish there first.
              locked: openId == d.id,
              onEdit: () => open(d, issue: false),
              onIssue: () => open(d, issue: true),
              onDelete: () => _delete(context, ref, d),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, SaleDraft d) async {
    final ok = await askConfirm(
      context,
      title: 'حذف المسودة',
      message: 'هل تريد حذف هذه المسودة؟',
      okText: 'حذف',
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(saleDraftsProvider.notifier).remove(d.id);
      if (context.mounted) showToast(context, 'تم حذف المسودة ✓');
    } on DataException catch (e) {
      if (context.mounted) showToast(context, e.messageAr);
    }
  }
}

class _DraftRow extends ConsumerWidget {
  const _DraftRow({
    super.key,
    required this.draft,
    required this.locked,
    required this.onEdit,
    required this.onIssue,
    required this.onDelete,
  });
  final SaleDraft draft;
  final bool locked;
  final VoidCallback onEdit, onIssue, onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final d = draft;
    final customer = d.customerId == null
        ? null
        : (ref.watch(customersProvider).value ?? const <Customer>[]).where((x) => x.id == d.customerId).firstOrNull?.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(d.title, style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
            ),
            const SizedBox(width: 8),
            Badge2(d.pieces.isEmpty ? 'عيار ${d.karat}' : 'عدد القطع: ${d.pieceCount}'),
          ],
        ),
        if (customer != null) Kv('العميل', customer, numeric: false),
        Kv('التاريخ', d.date),
        if (d.totalWeight > 0) Kv('الوزن', '${fw(d.totalWeight)} جم'),
        if (d.goldValue > 0) Kv('قيمة الذهب', DispCur.money(d.goldValue)),
        const SizedBox(height: 8),
        PillButton(
          label: 'تحويل إلى فاتورة',
          small: true,
          semanticsLabel: 'تحويل ${d.title} إلى فاتورة',
          onPressed: locked ? null : onIssue,
        ),
        const SizedBox(height: 8),
        TwoCols(
          PillButton(label: 'تعديل', kind: BtnKind.ghost, small: true, semanticsLabel: 'تعديل ${d.title}', onPressed: locked ? null : onEdit),
          PillButton(label: 'حذف', kind: BtnKind.danger, small: true, semanticsLabel: 'حذف ${d.title}', onPressed: locked ? null : onDelete),
        ),
      ],
    );
  }
}
