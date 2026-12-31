import 'package:gold_shop_app/features/customers/price_today.dart';
import 'package:gold_shop_app/features/customers/weight_search.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../settings/widgets/kit.dart';
import 'customer_detail_screen.dart';
import 'customer_form.dart';
import 'customers_logic.dart';
import 'customers_providers.dart';

/// الزبائن tab: search, add, list with debts.
class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String _q = '';
  bool _byWeight = false;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _switchSearch() => setState(() {
    _byWeight = !_byWeight;
    _q = '';
    _search.clear();
  });
  bool _searching = false;

  Widget _list(List<CustomerBalance> rows) {
    final c = context.shop;
    return ListCard(
                    children: [
                      for (final b in rows)
                        ListRow(
                          key: ValueKey('cust_${b.customer.id}'),
                          leading: IconBox(null, soft: true, round: true, text: b.customer.name.trim().isEmpty ? '؟' : String.fromCharCode(b.customer.name.trim().runes.first)),
                          title: b.customer.name,
                          subtitle: b.customer.phone.isEmpty ? null : b.customer.phone,
                          subtitleLtr: true,
                          trailing: b.balanceUsd > 0.005 ? TagPill(tx('باقي ${ltr(LocalCur.n2(b.balanceUsd))} ${LocalCur.sym}', 'المتبقي ${ltr(LocalCur.n2(b.balanceUsd))} ${LocalCur.sym}'), kind: TagKind.debt) : Text('${fCount(b.salesCount)} عملية', style: TextStyle(fontSize: 12, color: c.label)),
                          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: b.customer.id))),
                        ),
                    ],
                  );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(customerBalancesProvider).value ?? const <CustomerBalance>[];
    final list = filterCustomers(all, _q);
    final owed = totalOwed(all);
    final canAdd = ref.watch(currentRoleProvider)?.canAddCustomers ?? false;
    final desktop = isDesktopLayout(context);
    final branches = watchBranches(ref);
    final grouped = branches != null && branches.view == null;
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: desktop ? const EdgeInsets.fromLTRB(24, 22, 24, 24) : const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Center(
          child: ConstrainedBox(
            // Desktop: wider readable column.
            constraints: BoxConstraints(maxWidth: desktop ? desktopPageWidth : 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(tx('الزبائن', 'العملاء'), maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: Theme.of(context).textTheme.headlineLarge)),
                    if (branches != null)
                      QuietIcon(Icons.search_rounded, key: const ValueKey('cSearchOpen'), tooltip: 'بحث', onPressed: () => setState(() {
                        _searching = !_searching;
                        if (!_searching) {
                          _q = '';
                          _search.clear();
                        }
                      })),
                    if (ref.watch(featureOpenProvider(Features.priceToday))) ...[
                      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 116), child: const FittedBox(fit: BoxFit.scaleDown, child: PriceTodayButton())),
                      const SizedBox(width: 8),
                    ],
                    if (canAdd) PillButton(tx('+ زبون', '+ عميل'), key: const ValueKey('cAdd'), size: BtnSize.sm, onPressed: () => showCustomerForm(context, ref)),
                  ],
                ),
                const SizedBox(height: 12),
                const BranchPicker(),
                if (branches == null || _searching) TextField(
                  key: const ValueKey('cSearch'),
                  controller: _search,
                  keyboardType: _byWeight ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
                  autofocus: _searching,
                  onChanged: (v) => setState(() => _q = v),
                  decoration: InputDecoration(
                    hintText: _byWeight ? 'اكتب وزن القطعة' : 'ابحث بالاسم أو الرقم',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: ref.watch(featureOpenProvider(Features.weightSearch)) ? SearchModePill(byWeight: _byWeight, onTap: _switchSearch) : null,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: c.line, width: .5)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: c.line, width: .5)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: StatTile(label: tx('عدد الزبائن', 'عدد العملاء'), value: fCount(all.length))),
                    const SizedBox(width: 10),
                    Expanded(child: StatTile(label: 'مستحقات غير مسددة ${DispCur.sym}', value: DispCur.amt(owed), negative: owed > 0)),
                  ],
                ),
                const SizedBox(height: 16),
                if (ref.watch(numbersMaskedProvider))
                  const HiddenDataCard()
                else if (_byWeight)
                  WeightResults(
                    query: _q,
                    names: {for (final b in all) b.customer.id: b.customer.name},
                    onCustomer: (id) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: id))),
                  )
                else if (list.isEmpty)
                  Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(tx('لا يوجد زبائن', 'لا يوجد عملاء'), style: TextStyle(color: c.label))))
                else if (grouped)
                  for (final e in BranchStore.names.entries) ...[
                    if (list.any((b) => branches.of(b.customer.id) == e.key)) ...[
                      Padding(padding: const EdgeInsets.fromLTRB(6, 0, 6, 6), child: Text(e.value, style: TextStyle(fontWeight: FontWeight.w700, color: c.label))),
                      _list([for (final b in list) if (branches.of(b.customer.id) == e.key) b]),
                    ],
                  ]
                else
                  _list(list),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
