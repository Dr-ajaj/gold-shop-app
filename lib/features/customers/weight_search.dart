/// «البحث بالوزن»: the pill inside the customers' search box switches it from
/// names to the weight of a sold piece.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart' show allSalesProvider;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';

class SearchModePill extends StatelessWidget {
  const SearchModePill({super.key, required this.byWeight, required this.onTap});
  final bool byWeight;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      // Only as wide as its own words inside the search box.
      child: Center(widthFactor: 1, heightFactor: 1, child: InkWell(
        key: const ValueKey('searchMode'),
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Semantics(
          button: true,
          label: tr('تبديل البحث بين الاسم والوزن'),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: byWeight ? c.primary : null, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.primary)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(byWeight ? tr('الوزن') : tr('الاسم'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: byWeight ? c.text : c.value)),
                const SizedBox(width: 4),
                Icon(Icons.swap_horiz_rounded, size: 16, color: byWeight ? c.text : c.value),
              ],
            ),
          ),
        ),
      )),
    );
  }
}

/// The sold pieces of exactly this weight (to the hundredth), newest first.
List<Sale> salesOfWeight(Iterable<Sale> sales, String query) {
  final w = parseNum(query);
  if (query.trim().isEmpty || !w.isFinite) return const [];
  return [for (final s in sales) if ((s.weight - w).abs() < 0.005) s]..sort((a, b) => b.date.compareTo(a.date));
}

class WeightResults extends ConsumerWidget {
  const WeightResults({super.key, required this.query, required this.names, this.onCustomer});
  final String query;
  final Map<String, String> names;
  final void Function(String customerId)? onCustomer;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final hits = salesOfWeight(ref.watch(allSalesProvider).value ?? const <Sale>[], query);
    if (hits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text(query.trim().isEmpty ? tr('اكتب وزن القطعة') : tr('لا توجد قطعة بهذا الوزن'), style: TextStyle(color: c.label))),
      );
    }
    return ListCard(
      children: [
        for (final s in hits)
          ListRow(
            leading: const IconBox(Icons.scale_rounded, soft: true, round: true),
            title: tr('{0} · عيار {1}', [s.note.isEmpty ? tr('قطعة') : s.note, s.karat]),
            subtitle: '${s.date} · ${names[s.customerId] ?? tr('دون زبون')}',
            trailing: Text(tr('{0} غ', [f2(s.weight)]), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.value)),
            onTap: names.containsKey(s.customerId) && onCustomer != null ? () => onCustomer!(s.customerId!) : null,
          ),
      ],
    );
  }
}
