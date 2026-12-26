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

/// The last gold price stored before today; null = none kept.
final goldBeforeTodayProvider = StreamProvider<PriceSnapshot?>((ref) {
  final today = ref.watch(todayProvider);
  return ref
      .watch(priceSnapshotsRepoProvider)
      .watchHistory()
      .map((l) => (l.where((s) => s.gold.isNotEmpty && isoDay(s.takenAt.toLocal()).compareTo(today) < 0).toList()..sort((a, b) => b.takenAt.compareTo(a.takenAt))).firstOrNull);
});

String isoDay(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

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
      moved: (k) => branches?.moved(k, branches.view) ?? 0,
    );
    final prices = ref.watch(pricesStateProvider).value;
    final w = Wealth.of(stock, (k) => prices?.usdPerGram(k, _side));
    final before = ref.watch(goldBeforeTodayProvider).value;
    final was = before == null ? null : Wealth.of(stock, (k) => before.gold[k]?.usd(_side));
    final diff = was == null || !was.complete || !w.complete ? null : w.usd - was.usd;
    final top = w.lines.fold(0.0, (a, l) => l.usd > a ? l.usd : a);
    return DiamondPage(
      title: tr('ميزان الثروة'),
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
              Text(tr('قيمة ذهبك الآن'), style: TextStyle(fontSize: 13, color: c.label)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(wholeMoneySym(w.usd), key: const ValueKey('wealthTotal'), style: numberStyle(c, size: 34).copyWith(color: c.value)),
              ),
              if (diff != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(color: (diff < 0 ? c.danger : c.primary).withValues(alpha: .12), borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(diff < 0 ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded, size: 16, color: diff < 0 ? c.danger : c.primaryPress),
                        const SizedBox(width: 4),
                        Text(
                          '${wholeMoneySym(diff.abs())} ${tr('عن أمس')}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: diff < 0 ? c.danger : c.primaryPress),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              KvRow(tr('الوزن محوّلاً إلى عيار 24'), tr('{0} جم', [f2(w.pure)])),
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
                  sub: tr('{0} جم', [f2(l.grams)]),
                  value: l.usdPerGram == null ? '—' : wholeMoneySym(l.usd),
                  valueSub: l.usdPerGram == null ? null : tr('الجرام {0}', [LocalCur.n2(l.usdPerGram)]),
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
