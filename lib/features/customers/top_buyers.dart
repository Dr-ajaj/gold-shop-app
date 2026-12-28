import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/diamond/diamond_logic.dart' show bestCustomers;
import 'package:gold_shop_app/features/diamond/customer_field.dart' show shopCustomersProvider;
import 'package:gold_shop_app/features/diamond/diamond_page.dart' show wholeMoneySym;
import 'package:gold_shop_app/features/settings/settings_providers.dart' show allSalesProvider;
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/widgets/kit.dart';
import 'customer_detail_screen.dart';

enum TopPeriod { month, year, all }

/// «الأكثر شراءً» in «العملاء» (moved from «كبار العملاء», 2026-12-28): the
/// owner's ranking of who bought most, this month / this year / always. The
/// `vip` switch of the plan keeps it closed with a lock.
class TopBuyersCard extends ConsumerStatefulWidget {
  const TopBuyersCard({super.key});

  @override
  ConsumerState<TopBuyersCard> createState() => _TopBuyersCardState();
}

class _TopBuyersCardState extends ConsumerState<TopBuyersCard> {
  TopPeriod _period = TopPeriod.month;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final open = ref.watch(featureOpenProvider(Features.vip));
    final title = Text(tr('الأكثر شراءً'), style: TextStyle(fontFamily: AppFonts.heading, fontSize: 16, fontWeight: FontWeight.w700, color: c.value));
    if (!open) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: ListCard(
          children: [
            ListRow(
              key: const ValueKey('topBuyersLocked'),
              leading: const LockBadge(child: IconBox(Icons.workspace_premium_outlined)),
              title: tr('الأكثر شراءً'),
              subtitle: tr('ترتيب عملائك حسب مشترياتهم'),
              onTap: () => showToast(context, settingsToolLockedMessage),
            ),
          ],
        ),
      );
    }
    final today = ref.watch(todayProvider);
    final since = switch (_period) {
      TopPeriod.month => '${today.substring(0, 7)}-01',
      TopPeriod.year => '${today.substring(0, 4)}-01-01',
      TopPeriod.all => '',
    };
    final best = bestCustomers(ref.watch(shopCustomersProvider).value ?? const <Customer>[], ref.watch(allSalesProvider).value ?? const [], since: since);
    final shown = best.take(_all ? 10 : 3).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ShopCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 10), child: title),
            Seg<TopPeriod>(
              key: const ValueKey('topPeriod'),
              small: true,
              options: [(TopPeriod.month, tr('هذا الشهر')), (TopPeriod.year, tr('هذه السنة')), (TopPeriod.all, tr('كل المدة'))],
              value: _period,
              onChanged: (v) => setState(() => _period = v),
            ),
            const SizedBox(height: 8),
            if (best.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Center(child: Text(tr('لا توجد مبيعات بأسماء عملاء'), style: TextStyle(color: c.label))),
              ),
            for (final (i, w) in shown.indexed)
              ListRow(
                key: ValueKey('top_${w.customer.id}'),
                leading: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: i < 3 ? c.ink : c.soft, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: numberStyle(c, size: 14).copyWith(color: i < 3 ? c.onInk : c.value)),
                ),
                title: w.customer.name,
                subtitle: tr('المشتريات {0} · {1} جم', [fCount(w.count), f2(w.grams)]),
                trailing: Text(wholeMoneySym(w.usd), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.value)),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: w.customer.id))),
              ),
            if (best.length > 3)
              Align(
                child: TextButton(
                  key: const ValueKey('topMore'),
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all ? tr('عرض أقل') : tr('عرض أول 10'), style: TextStyle(color: c.primaryPress, fontWeight: FontWeight.w700)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
