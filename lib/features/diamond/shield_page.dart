import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart' hide StatTile;
import 'package:gold_shop_app/core/widgets/numbers.dart' show StatCard, StatGrid;
import 'package:material_ui/material_ui.dart';

import 'diamond_logic.dart';
import 'diamond_page.dart';

enum ShieldPeriod { today, month, all }

/// «الدرع الذهبي»: the gold to buy so that what was sold is replaced.
class ShieldPage extends ConsumerStatefulWidget {
  const ShieldPage({super.key});

  @override
  ConsumerState<ShieldPage> createState() => _ShieldPageState();
}

class _ShieldPageState extends ConsumerState<ShieldPage> {
  ShieldPeriod _period = ShieldPeriod.month;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final branches = watchBranches(ref);
    final today = ref.watch(todayProvider);
    final side = ref.watch(shopSettingsProvider.select((s) => s.value?.pricePick)) ?? Side.sell;
    bool mine(String id) => branches?.visible(id) ?? true;
    final s = Shield.of(
      (ref.watch(allSalesProvider).value ?? const <Sale>[]).where((x) => mine(x.id)),
      (ref.watch(allPurchasesProvider).value ?? const <Purchase>[]).where((x) => mine(x.id)),
      switch (_period) {
        ShieldPeriod.today => (d) => d == today,
        ShieldPeriod.month => (d) => d.startsWith(today.substring(0, 7)),
        ShieldPeriod.all => (_) => true,
      },
      pureUsdOf(ref.watch(pricesStateProvider).value, side),
    );
    final done = s.needPure == 0;
    final change = s.change ?? 0;
    return DiamondPage(
      title: tr('الدرع الذهبي'),
      start: [
        const BranchPicker(),
        Seg<ShieldPeriod>(
          options: [(ShieldPeriod.today, Terms.english ? 'Today' : tr('اليوم')), (ShieldPeriod.month, tr('هذا الشهر')), (ShieldPeriod.all, tr('كل المدة'))],
          value: _period,
          onChanged: (v) => setState(() => _period = v),
        ),
        const SizedBox(height: 12),
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(done ? tr('مبيعاتك معوّضة بالكامل') : tr('الذهب المطلوب شراؤه'), style: TextStyle(fontSize: 13, color: c.label)),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(
                  text: tr('{0} جم', [f2(s.needPure)]),
                  children: [TextSpan(text: '  ${tr('عيار 24')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: c.label))],
                ),
                key: const ValueKey('shieldNeed'),
                style: numberStyle(c, size: 34).copyWith(color: c.value),
              ),
              if (!done && s.costToday != null) ...[
                const SizedBox(height: 12),
                StatGrid(
                  wide: const {2},
                  children: [
                    StatCard(label: tr('كلفته اليوم'), value: wholeMoney(s.costToday!), unit: LocalCur.sym),
                    StatCard(label: tr('كلفته يوم البيع'), value: wholeMoney(s.costAtSale!), unit: LocalCur.sym),
                    StatCard(
                      label: change > 0 ? tr('ارتفعت الكلفة عليك') : tr('انخفضت الكلفة'),
                      value: wholeMoney(change.abs()),
                      unit: LocalCur.sym,
                      valueColor: change > 0 ? c.danger : c.primaryPress,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
      end: [
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle(tr('حسب العيار')),
              for (final l in s.lines)
                KaratBar(
                  karat: l.karat,
                  sub: tr('المباع {0} · المشترى {1}', [f2(l.sold), f2(l.bought)]),
                  value: l.need > .005 ? tr('{0} جم', [f2(l.need)]) : tr('معوّض'),
                  valueSub: l.need > .005 ? tr('المتبقي') : (l.need < -.005 ? tr('زيادة {0} جم', [f2(-l.need)]) : null),
                  color: l.need > .005 ? null : c.primaryPress,
                  fraction: NumMask.on ? 0 : (l.sold <= 0 ? 1 : l.bought / l.sold),
                ),
              if (s.lines.isEmpty) Text(tr('لا توجد مبيعات في هذه المدة'), style: TextStyle(color: c.label)),
            ],
          ),
        ),
      ],
    );
  }
}
