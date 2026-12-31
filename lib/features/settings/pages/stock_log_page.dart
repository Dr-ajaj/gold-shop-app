import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/kit.dart';

/// «سجل الحركة» of the sample account.
void openStockPage(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

String signedGrams(double g) => '${g > 0 ? '+' : '−'}${f2(g.abs())}';

String _day(DateTime d) => '${d.day} ${monthsAr[d.month - 1]} ${d.year}';

class StockLogPage extends ConsumerStatefulWidget {
  const StockLogPage({super.key});

  @override
  ConsumerState<StockLogPage> createState() => _StockLogPageState();
}

class _StockLogPageState extends ConsumerState<StockLogPage> {
  int _karat = 0;

  @override
  Widget build(BuildContext context) {
    final s = watchBranches(ref);
    final c = context.shop;
    final rows = [for (final m in s?.movements(s.view) ?? const <Movement>[]) if (_karat == 0 || m.karat == _karat) m];
    String two(int n) => n.toString().padLeft(2, '0');
    return SubPage(
      title: tr('سجل الحركة'),
      backLabel: tr('المخزون'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const BranchPicker(),
          Seg<int>(
            key: const ValueKey('logKarat'),
            small: true,
            options: [(0, tr('الكل')), for (final k in karatsWith([for (final m in s?.movements(s.view) ?? const <Movement>[]) m.karat])) (k, '$k')],
            value: _karat,
            onChanged: (v) => setState(() => _karat = v),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty) ShopCard(child: Text(tr('لا توجد حركة'))),
          for (final m in rows)
            ShopCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.title, style: TextStyle(color: c.value, fontWeight: FontWeight.w700)),
                        Text([tr('عيار {0}', [m.karat]), if (m.by.isNotEmpty) m.by].join(' · '), style: TextStyle(fontSize: 12, color: c.label)),
                        Text(m.timed ? '${_day(m.at)} ${two(m.at.hour)}:${two(m.at.minute)}' : _day(m.at), style: TextStyle(fontSize: 12, color: c.label)),
                      ],
                    ),
                  ),
                  Text('${signedGrams(m.grams)} g', textDirection: TextDirection.ltr, style: numberStyle(c, size: 15).copyWith(color: m.grams < 0 ? c.danger : c.ok)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
