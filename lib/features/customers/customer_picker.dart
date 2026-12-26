/// «الزبون (اختياري)» field used by the sale / purchase / exchange forms:
/// a searchable sheet with «+ زبون جديد» at the top, so a new customer can be
/// added (same form, validation and repository as الزبائن) without leaving the form.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'customer_form.dart';

/// What the picker sheet returned (`null` = dismissed, nothing changes).
sealed class _Pick {
  const _Pick();
}

class _Chosen extends _Pick {
  const _Chosen(this.id);
  final String? id;
}

class _AddNew extends _Pick {
  const _AddNew(this.name);
  final String name;
}

/// Customers whose name or phone digits match [query].
List<Customer> matchCustomers(List<Customer> all, String query) {
  final q = query.trim();
  if (q.isEmpty) return all;
  final digits = normDigits(q).replaceAll(RegExp(r'\D'), '');
  return [
    for (final c in all)
      if (c.name.contains(q) || (digits.isNotEmpty && normDigits(c.phone).replaceAll(RegExp(r'\D'), '').contains(digits))) c,
  ];
}

class CustomerPickerField extends ConsumerWidget {
  const CustomerPickerField({super.key, required this.value, required this.onChanged});

  /// Selected customer id, `null` = «— بدون —».
  final String? value;
  final ValueChanged<String?> onChanged;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final pick = await showAppSheet<_Pick>(context, title: tx('الزبون', 'العميل'), builder: (_) => _PickerSheet(selected: value));
    if (!context.mounted) return;
    switch (pick) {
      case _Chosen(:final id):
        if (id != value) onChanged(id);
      case _AddNew(:final name):
        final created = await showCustomerForm(context, ref, initialName: name);
        if (created != null && context.mounted) onChanged(created.id);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hidden from the developer: no existing customer is ever named.
    final customers = ref.watch(numbersMaskedProvider) ? const <Customer>[] : ref.watch(customersProvider).value ?? const <Customer>[];
    final name = value == null ? null : customers.where((c) => c.id == value).firstOrNull?.name;
    return PickerBox(
      key: const ValueKey('customerPicker'),
      text: name ?? tr('— بدون —'),
      numeric: false,
      semanticsLabel: tx('الزبون', 'العميل'),
      onTap: () => _open(context, ref),
    );
  }
}

class _PickerSheet extends ConsumerStatefulWidget {
  const _PickerSheet({required this.selected});
  final String? selected;
  @override
  ConsumerState<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends ConsumerState<_PickerSheet> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    // Hidden from the developer: only «— بدون —» (no customers, no add).
    final hidden = ref.watch(numbersMaskedProvider);
    final all = hidden ? const <Customer>[] : ref.watch(customersProvider).value ?? const <Customer>[];
    final canAdd = !hidden && ref.watch(currentRoleProvider.select((r) => r?.canAddCustomers ?? false));
    final q = _q.text.trim();
    final hits = matchCustomers(all, q);
    final typedNew = q.isNotEmpty && hits.isEmpty && normDigits(q).replaceAll(RegExp(r'[\d\s+-]'), '').isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInput(
          key: const ValueKey('customerSearch'),
          controller: _q,
          hint: tr('ابحث بالاسم أو الرقم'),
          semanticsLabel: tx('بحث عن زبون', 'بحث عن عميل'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        if (canAdd)
          _Row(
            key: const ValueKey('customerAddNew'),
            text: typedNew ? tr('+ إضافة "{0}"', [q]) : tx('+ زبون جديد', '+ عميل جديد'),
            accent: true,
            onTap: () => Navigator.of(context).pop(_AddNew(typedNew ? q : '')),
          ),
        if (q.isEmpty) _Row(text: tr('— بدون —'), selected: widget.selected == null, onTap: () => Navigator.of(context).pop(const _Chosen(null))),
        for (final cu in hits)
          _Row(
            text: cu.name,
            sub: cu.phone,
            selected: cu.id == widget.selected,
            onTap: () => Navigator.of(context).pop(_Chosen(cu.id)),
          ),
        if (q.isNotEmpty && hits.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(tx('لا يوجد زبون بهذا الاسم', 'لا يوجد عميل بهذا الاسم'), textAlign: TextAlign.center, style: TextStyle(color: c.label, fontSize: 14)),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.text, required this.onTap, this.sub = '', this.selected = false, this.accent = false});
  final String text, sub;
  final bool selected, accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line, width: .5))),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  color: accent ? c.value : c.text,
                  fontWeight: accent || selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ),
            if (sub.isNotEmpty)
              Text(sub, textDirection: TextDirection.ltr, style: numberStyle(c, size: 13, weight: FontWeight.w400).copyWith(color: c.label)),
            if (selected) ...[const SizedBox(width: 8), Icon(Icons.check_rounded, size: 18, color: c.value)],
          ],
        ),
      ),
    );
  }
}
