import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../settings/widgets/kit.dart';
import 'customers_logic.dart';

/// Add (`customer == null`) or edit a customer: name + phone.
/// Resolves to the saved customer, or `null` when cancelled.
Future<Customer?> showCustomerForm(BuildContext context, WidgetRef ref, {Customer? customer, String initialName = ''}) =>
    showShopSheet<Customer>(context, (ctx) => _CustomerForm(customer: customer, ref: ref, initialName: initialName));

class _CustomerForm extends StatefulWidget {
  const _CustomerForm({required this.customer, required this.ref, this.initialName = ''});
  final Customer? customer;
  final String initialName;
  final WidgetRef ref;
  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  late final _name = TextEditingController(text: widget.customer?.name ?? widget.initialName);
  late final _phone = TextEditingController(text: widget.customer?.phone ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    final err = validateCustomer(_name.text, _phone.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final repo = widget.ref.read(customersRepoProvider);
    try {
      final c = widget.customer;
      final Customer saved;
      if (c == null) {
        saved = await repo.add(Customer.create(name: _name.text.trim(), phone: _phone.text.trim()));
      } else {
        saved = c.copyWith(name: _name.text.trim(), phone: _phone.text.trim());
        await repo.update(saved);
      }
      if (!mounted) return;
      Navigator.pop(context, saved);
      showToast(context, tr('تم الحفظ ✓'));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(widget.customer == null ? tx('زبون جديد', 'عميل جديد') : tx('تعديل زبون', 'تعديل عميل')),
        LabeledField(label: tr('الاسم'), controller: _name, autofocus: true, fieldKey: const ValueKey('cuName')),
        LabeledField(label: tx('رقم الموبايل (واتساب)', 'رقم الجوال (واتساب)'), controller: _phone, numeric: true, keyboardType: TextInputType.phone, hint: '09xx xxx xxx', fieldKey: const ValueKey('cuPhone')),
        ErrorLine(_error),
        Row(
          children: [
            Expanded(child: PillButton(tr('حفظ'), onPressed: _save)),
            const SizedBox(width: 10),
            Expanded(child: PillButton(tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.pop(context))),
          ],
        ),
      ],
    );
  }
}
