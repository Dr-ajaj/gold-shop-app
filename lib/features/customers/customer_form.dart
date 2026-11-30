import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/widgets/kit.dart';
import 'customers_logic.dart';

/// Add (`customer == null`) or edit a customer: name + phone.
Future<void> showCustomerForm(BuildContext context, WidgetRef ref, {Customer? customer}) =>
    showShopSheet<void>(context, (ctx) => _CustomerForm(customer: customer, ref: ref));

class _CustomerForm extends StatefulWidget {
  const _CustomerForm({required this.customer, required this.ref});
  final Customer? customer;
  final WidgetRef ref;
  @override
  State<_CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends State<_CustomerForm> {
  late final _name = TextEditingController(text: widget.customer?.name ?? '');
  late final _phone = TextEditingController(text: widget.customer?.phone ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final err = validateCustomer(_name.text, _phone.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final repo = widget.ref.read(customersRepoProvider);
    try {
      final c = widget.customer;
      if (c == null) {
        await repo.add(Customer.create(name: _name.text.trim(), phone: _phone.text.trim()));
      } else {
        await repo.update(c.copyWith(name: _name.text.trim(), phone: _phone.text.trim()));
      }
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, 'تم الحفظ ✓');
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(widget.customer == null ? 'زبون جديد' : 'تعديل زبون'),
        LabeledField(label: 'الاسم', controller: _name, autofocus: true, fieldKey: const ValueKey('cuName')),
        LabeledField(label: 'رقم الموبايل (واتساب)', controller: _phone, numeric: true, keyboardType: TextInputType.phone, hint: '09xx xxx xxx', fieldKey: const ValueKey('cuPhone')),
        ErrorLine(_error),
        Row(
          children: [
            Expanded(child: PillButton('حفظ', onPressed: _save)),
            const SizedBox(width: 10),
            Expanded(child: PillButton('إلغاء', kind: BtnKind.ghost, onPressed: () => Navigator.pop(context))),
          ],
        ),
      ],
    );
  }
}
