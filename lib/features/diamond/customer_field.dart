import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart' show matchCustomers;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

/// All customers of the shop.
final shopCustomersProvider = StreamProvider<List<Customer>>((ref) => ref.watch(customersRepoProvider).watchCustomers());

/// Finds a customer by typing; [chosen] = id of the picked one.
class CustomerField extends ConsumerStatefulWidget {
  const CustomerField({super.key, required this.chosen, required this.onChanged});
  final String? chosen;
  final ValueChanged<Customer?> onChanged;

  @override
  ConsumerState<CustomerField> createState() => _CustomerFieldState();
}

class _CustomerFieldState extends ConsumerState<CustomerField> {
  late final _name = TextEditingController(text: _all.where((x) => x.id == widget.chosen).firstOrNull?.name ?? '');
  List<Customer> get _all => ref.read(shopCustomersProvider).value ?? const [];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(shopCustomersProvider);
    final found = widget.chosen != null || _name.text.trim().isEmpty ? const <Customer>[] : matchCustomers(_all, _name.text).take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: tr('العميل'),
          controller: _name,
          hint: tr('الاسم أو رقم الجوال'),
          fieldKey: const ValueKey('customerField'),
          onChanged: (_) {
            widget.onChanged(null);
            setState(() {});
          },
        ),
        if (found.isNotEmpty) ...[
          ListCard(
            children: [
              for (final x in found)
                ListRow(
                  title: x.name,
                  subtitle: x.phone,
                  subtitleLtr: true,
                  chevron: false,
                  onTap: () {
                    _name.text = x.name;
                    widget.onChanged(x);
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}
