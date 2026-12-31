import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'diamond_logic.dart';
import 'diamond_page.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart' show toolGramsProvider;

/// «ميزان الثروة»: what the shop's gold is worth right now.
class WealthPage extends ConsumerStatefulWidget {
  const WealthPage({super.key});

  @override
  ConsumerState<WealthPage> createState() => _WealthPageState();
}

class _WealthPageState extends ConsumerState<WealthPage> {
  Side _side = Side.buy;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final branches = watchBranches(ref);
    final stock = stockLines(
      opening: ref.watch(stockOpeningProvider).value ?? const {},
      purchases: ref.watch(allPurchasesProvider).value ?? const [],
      sales: ref.watch(allSalesProvider).value ?? const [],
      moved: (k) => branches?.moved(k, branches.view) ?? 0, tools: branches?.view == null ? ref.watch(toolGramsProvider) : null,
    );
    final prices = ref.watch(pricesStateProvider).value;
    final w = Wealth.of(stock, (k) => prices?.usdPerGram(k, _side));
    final top = w.lines.fold(0.0, (a, l) => l.usd > a ? l.usd : a);
    return DiamondPage(
      title: wealthName,
      start: [
        const BranchPicker(),
        Seg<Side>(
          options: [(Side.buy, tr('على سعر الشراء')), (Side.sell, tr('على سعر البيع'))],
          value: _side,
          onChanged: (v) => setState(() => _side = v),
        ),
        const SizedBox(height: 12),
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(wealthSub(), key: const ValueKey('wealthCurrency'), style: TextStyle(fontSize: 13, color: c.label)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(wealthMoneySym(w.usd), key: const ValueKey('wealthTotal'), style: numberStyle(c, size: 34).copyWith(color: c.value)),
              ),
              const SizedBox(height: 12),
              KvRow(tr('الوزن محوّلاً إلى عيار 24'), gx('{0} جم', [f2(w.pure)])),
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
              for (final l in w.lines)
                KaratBar(
                  karat: l.karat,
                  sub: gx('{0} جم', [f2(l.grams)]),
                  value: l.usdPerGram == null ? '—' : wealthMoneySym(l.usd),
                  valueSub: l.usdPerGram == null ? null : gx('الجرام {0}', [DispCur.amt(l.usdPerGram)]),
                  fraction: NumMask.on || top == 0 ? 0 : l.usd / top,
                ),
              if (w.lines.isEmpty) Text(tr('أدخل الرصيد الافتتاحي في المخزون'), style: TextStyle(color: c.label)),
            ],
          ),
        ),
      ],
    );
  }
}
