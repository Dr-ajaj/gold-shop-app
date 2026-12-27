import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/numbers.dart' show StatCard, StatGrid;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart' show allPurchasesProvider, allSalesProvider, stockOpeningProvider;
import 'package:gold_shop_app/features/settings/widgets/kit.dart' hide StatTile;
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart';
import 'seasons.dart';

/// «بوصلة المواسم»: what the last Ramadan and Eid sold, and what is missing now
/// to be ready for the next one.
class SeasonsPage extends ConsumerStatefulWidget {
  const SeasonsPage({super.key});

  @override
  ConsumerState<SeasonsPage> createState() => _SeasonsPageState();
}

class _SeasonsPageState extends ConsumerState<SeasonsPage> {
  Season? _picked;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final today = ref.watch(todayProvider);
    final branches = watchBranches(ref);
    final season = _picked ?? nearestSeason(today);
    final (:next, :last) = seasonTurns(season, today);
    bool mine(String id) => branches?.visible(id) ?? true;
    final sales = [for (final s in ref.watch(allSalesProvider).value ?? const <Sale>[]) if (mine(s.id)) s];
    final purchases = [for (final p in ref.watch(allPurchasesProvider).value ?? const <Purchase>[]) if (mine(p.id)) p];
    final stock = stockLines(opening: ref.watch(stockOpeningProvider).value ?? const {}, purchases: purchases, sales: sales, moved: (k) => branches?.moved(k, branches.view) ?? 0);
    final r = last == null ? null : SeasonReport.of(sales, last);
    final empty = r == null || r.count == 0;
    final needs = empty ? const <({int karat, double sold, double have, double need})>[] : seasonNeeds(r, stock);
    final wait = next == null ? null : daysUntil(next.from, today);
    Widget small(String t) => Text(t, style: TextStyle(fontSize: 13, color: c.label));
    return DiamondPage(
      title: tr('بوصلة المواسم'),
      start: [
        const BranchPicker(),
        Seg<Season>(options: [for (final s in Season.values) (s, s.label)], value: season, onChanged: (v) => setState(() => _picked = v)),
        const SizedBox(height: 12),
        if (next != null && wait != null)
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                small(wait <= 0 ? tr('الموسم الآن') : tr('يبدأ بعد')),
                const SizedBox(height: 4),
                Text(
                  wait <= 0 ? season.label : tr('{0} يوماً', [wait]),
                  key: const ValueKey('seasonWait'),
                  style: numberStyle(c, size: 34).copyWith(color: c.value),
                ),
                const SizedBox(height: 4),
                small(tr('{0} حسب تقويم أم القرى', [next.from])),
              ],
            ),
          ),
        if (!empty)
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('الموسم الماضي')),
                StatGrid(
                  children: [
                    StatCard(label: tr('الوزن المباع'), value: f2(r.grams), unit: tr('جم')),
                    StatCard(label: tr('عدد العمليات'), value: fCount(r.count)),
                  ],
                ),
                if (r.times case final t? when !NumMask.on) ...[
                  const SizedBox(height: 10),
                  small(tr('مبيعات اليوم الواحد كانت {0} ضعف الأيام العادية', [t.toStringAsFixed(1)])),
                ],
              ],
            ),
          ),
      ],
      end: [
        if (empty)
          ShopCard(
            child: Center(
              child: Text(tr('لا توجد مبيعات مسجلة من الموسم الماضي. سجّل مبيعات هذا الموسم لتظهر المقارنة في الموسم القادم.'), textAlign: TextAlign.center, style: TextStyle(color: c.label, height: 1.6)),
            ),
          )
        else ...[
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('جهّز بضاعتك')),
                for (final n in needs)
                  KaratBar(
                    karat: n.karat,
                    sub: tr('بيع {0} جم · لديك {1} جم', [f2(n.sold), f2(n.have)]),
                    value: n.need > 0 ? tr('{0} جم', [f2(n.need)]) : tr('يكفي'),
                    valueSub: n.need > 0 ? tr('ناقص') : null,
                    fraction: NumMask.on ? 0 : n.have / n.sold,
                    color: n.need > 0 ? c.value : c.ok,
                  ),
              ],
            ),
          ),
          if (r.names.isNotEmpty)
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('الأكثر مبيعاً في الموسم')),
                  for (final (name, g) in r.names) NameBar(name: name, value: tr('{0} جم', [f2(g)]), fraction: NumMask.on ? 0 : g / r.names.first.$2),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
