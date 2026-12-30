/// The date and its net in the home header (Saudi app, بيع): the date opens
/// the day or month picker, the net opens the month's summary in money.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart' show saudiModeProvider;
import 'package:gold_shop_app/features/purchases/purchases_providers.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../sales_providers.dart';
import 'ui.dart';

/// The header shows the date and net (Saudi app, on «بيع»).
final periodChipsShownProvider = Provider<bool>((ref) {
  if (!ref.watch(saudiModeProvider)) return false;
  final canBuy = ref.watch(currentRoleProvider.select((r) => r?.canManagePurchases ?? false));
  return !canBuy || ref.watch(mainSegmentProvider) == MainSegment.sale;
});

/// The date and net pill in the home header: the Saudi app, on «بيع» and
/// «شراء» alike, so the header never shows an empty space (owner,
/// 2026-12-30). The net is always the sales' net of the period.
final periodPillShownProvider = Provider<bool>((ref) => ref.watch(saudiModeProvider));

/// «شهري» carries the month's net up here, so the month bar steps aside.
final monthBarHiddenProvider = Provider<bool>((ref) => ref.watch(periodChipsShownProvider) && ref.watch(saleModeProvider) == SaleMode.month);

/// Date chip + net chip, after the account chip.
class PeriodChips extends ConsumerWidget {
  const PeriodChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(periodPillShownProvider)) return const SizedBox.shrink();
    final c = context.shop;
    final mode = ref.watch(saleModeProvider);
    final d = ref.watch(selDateProvider);
    final today = ref.watch(todayProvider);
    final day = mode == SaleMode.day;
    final p = d.split('-');
    final dateText = day ? (p[0] == today.substring(0, 4) ? '${dayNameAr(d)} ${p[2]}/${p[1]}' : '${p[2]}/${p[1]}/${p[0]}') : monthLabel(d.substring(0, 7));
    final net = totals(ref.watch(modeSalesProvider(mode)).where((s) => s.counts).map((s) => s.input)).net;
    // One oval, two halves: the date (opens the picker) | its net (opens the
    // month's summary).
    Widget half(Key key, String label, VoidCallback onTap, EdgeInsetsDirectional pad, Widget child) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: key,
        onTap: onTap,
        child: Padding(padding: pad, child: Center(widthFactor: 1, child: child)),
      ),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: Material(
        color: c.card,
        shape: StadiumBorder(side: BorderSide(color: c.line, width: .5)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: 30,
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 12, color: c.value),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                half(
                  const ValueKey('periodDate'),
                  day ? tr('اليوم: {0}', [d]) : tr('الشهر: {0}', [monthLabel(d.substring(0, 7))]),
                  () => pickPeriod(context, ref),
                  const EdgeInsetsDirectional.only(start: 11, end: 9),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_outlined, size: 14, color: c.primaryPress),
                      const SizedBox(width: 6),
                      Text(dateText),
                    ],
                  ),
                ),
                Container(width: .5, height: 16, color: c.line),
                half(
                  const ValueKey('periodNet'),
                  tr('{0}: {1}', [day ? tr('صافي اليوم') : tr('صافي الشهر'), f4(net)]),
                  () => showMonthSummary(context),
                  const EdgeInsetsDirectional.only(start: 9, end: 12),
                  Text(
                    '${f4(net)}${tx(' غ', ' جم')}',
                    textDirection: TextDirection.ltr,
                    style: numberStyle(c, size: 13, weight: FontWeight.w600).copyWith(color: net < 0 && !NumMask.on ? negColor : c.value),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The day picker in «يومي», the month one in «شهري»; switches the view as
/// the old «اليوم» / «الشهر» field did.
Future<void> pickPeriod(BuildContext context, WidgetRef ref) async {
  final d = ref.read(selDateProvider);
  final today = ref.read(todayProvider);
  if (ref.read(saleModeProvider) == SaleMode.day) {
    final x = await pickDay(
      context,
      d,
      dayCounts: saleDayCounts(ref.read(monthSalesProvider(d.substring(0, 7))).value ?? const []),
      loadMonthCounts: (ym) async => saleDayCounts(await ref.read(monthSalesProvider(ym).future)),
    );
    if (x != null) ref.read(selDateProvider.notifier).set(x);
  } else {
    final ym = await pickMonth(context, d.substring(0, 7), max: today.substring(0, 7));
    if (ym != null) ref.read(selDateProvider.notifier).set(ym == today.substring(0, 7) ? today : '$ym-01');
  }
}

/// Money of one month, USD. Exchanges (a sale and an intake sharing one
/// exchange id) count on their own line, not in sales or purchases.
@immutable
class MonthMoney {
  const MonthMoney({this.sales = 0, this.purchases = 0, this.exchange = 0, this.workshop = 0, this.salesN = 0, this.purchasesN = 0, this.exchangeN = 0, this.workshopN = 0, this.advancesHeld = 0});

  /// Money received for sales.
  final double sales;

  /// Paid for gold bought (purchases and scrap).
  final double purchases;

  /// What customers paid on exchanges (new piece − old gold); negative when
  /// the shop paid back.
  final double exchange;

  /// Repair fees and order deposits taken this month. The Saudi base
  /// ([monthMoney] with `ym`): paid upfront this month on orders not yet
  /// delivered, plus the whole fee of repairs delivered this month; a
  /// delivered custom order counts through its sale only.
  final double workshop;
  final int salesN, purchasesN, exchangeN, workshopN;

  /// The Saudi base: the part of [workshop] paid upfront this month on
  /// orders not delivered yet (it leaves [workshop] at delivery).
  final double advancesHeld;

  double get net => sales - purchases + exchange + workshop;
}

MonthMoney monthMoney({
  required Iterable<Sale> sales,
  required Iterable<Purchase> purchases,
  Iterable<ScrapPurchase> scrap = const [],
  Iterable<ShopOrder> orders = const [],
  String? ym,
}) {
  var s = 0.0, b = 0.0, x = 0.0, w = 0.0, held = 0.0;
  var sn = 0, bn = 0, wn = 0;
  final exchanges = <String>{};
  for (final v in sales) {
    if (!v.counts) continue;
    if (v.exchangeId != null) {
      exchanges.add(v.exchangeId!);
      x += v.receivedUsd;
    } else {
      s += v.receivedUsd;
      sn++;
    }
  }
  for (final p in purchases) {
    if (p.deletedAt != null) continue;
    if (p.exchangeId != null) {
      exchanges.add(p.exchangeId!);
      x -= p.total;
    } else {
      b += p.total;
      bn++;
    }
  }
  for (final p in scrap) {
    if (p.deletedAt != null) continue;
    b += p.total;
    bn++;
  }
  for (final o in orders) {
    if (o.deletedAt != null) continue;
    if (ym != null && (o.status != OrderStatus.delivered || o.settled)) {
      // The Saudi base: what is paid upfront counts under «الورشة» in the
      // month it was paid, only until delivery. Once delivered, a custom
      // order counts only through its sale (the upfront money is inside that
      // sale) and a repair counts its whole fee in the month it was
      // delivered. Nothing is counted twice.
      if (o.status != OrderStatus.delivered) {
        if (o.date.startsWith(ym) && o.deposit > 0) {
          w += o.deposit;
          held += o.deposit;
          wn++;
        }
      } else if (o.kind == OrderKind.repair && o.deliveredOn!.startsWith(ym) && o.total > 0) {
        w += o.total;
        wn++;
      }
      continue;
    }
    // Delivered before v197 on the Saudi base: counted as before, in its month.
    if (ym != null && !o.date.startsWith(ym)) continue;
    final v = o.kind == OrderKind.repair && o.price > 0 ? o.price : o.deposit;
    if (v <= 0) continue;
    w += v;
    wn++;
  }
  return MonthMoney(sales: s, purchases: b, exchange: x, workshop: w, salesN: sn, purchasesN: bn, exchangeN: exchanges.length, workshopN: wn, advancesHeld: held);
}

/// The month of the open date, in money: sales, purchases, exchange,
/// workshop and the net, in the shop's currency.
Future<void> showMonthSummary(BuildContext context) {
  final ym = ProviderScope.containerOf(context, listen: false).read(selDateProvider).substring(0, 7);
  return showAppSheet<void>(context, title: tr('ملخص {0}', [monthLabel(ym)]), builder: (_) => const MonthSummary());
}

class MonthSummary extends ConsumerWidget {
  const MonthSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final ym = ref.watch(selDateProvider.select((d) => d.substring(0, 7)));
    final current = ym == ref.watch(todayProvider).substring(0, 7);
    final workshopOpen = ref.watch(featureOpenProvider(Features.workshop));
    // The Saudi base sorts the orders by month itself (delivery month).
    final books = HomeShop.saudi;
    bool inMonth(ShopOrder o) => books || o.date.startsWith(ym);
    final m = monthMoney(
      sales: ref.watch(monthSalesProvider(ym)).value ?? const [],
      purchases: ref.watch(monthPurchasesProvider(ym)).value ?? const [],
      scrap: ref.watch(monthScrapProvider(ym)).value ?? const [],
      orders: workshopOpen
          ? [
              ...?ref.watch(shopOrdersProvider(OrderKind.repair)).value?.where(inMonth),
              ...?ref.watch(shopOrdersProvider(OrderKind.custom)).value?.where(inMonth),
            ]
          : const [],
      ym: books ? ym : null,
    );
    Widget row(String label, String sub, double usd, {String sign = ''}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 15, color: c.value, fontWeight: FontWeight.w600)),
                Text(sub, style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
          Text(_money(usd, sign: sign), textDirection: TextDirection.ltr, style: numberStyle(c, size: 16, weight: FontWeight.w600).copyWith(color: usd < 0 && !NumMask.on ? negColor : c.value)),
        ],
      ),
    );
    Widget line() => Divider(height: .5, thickness: .5, color: c.line, indent: 16, endIndent: 16);
    String ops(int n) => tr('{0} عملية', [fCount(n)]);
    return Column(
      key: const ValueKey('monthSummary'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(current ? tr('من أول الشهر حتى اليوم') : tr('الشهر كامل'), textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label)),
        const SizedBox(height: 14),
        DecoratedBox(
          decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line, width: .5)),
          child: Column(
            children: [
              row(tr('المبيعات'), ops(m.salesN), m.sales),
              line(),
              row(tr('المشتريات'), ops(m.purchasesN), m.purchases, sign: m.purchases > 0 ? '− ' : ''),
              line(),
              row(tx('التبديل', 'الاستبدال'), ops(m.exchangeN), m.exchange),
              if (workshopOpen) ...[
                line(),
                books
                    ? row(tr('الورشة'), tx('مدفوع مقدماً قبل التسليم وأجور التصليحات المسلّمة · ${fCount(m.workshopN)}', tr('مدفوع مقدماً قبل التسليم وأجور الإصلاحات المسلّمة · {0}', [fCount(m.workshopN)])), m.workshop)
                    : row(tr('الورشة'), tr('أجور التصليح وعربون الطلبات · {0}', [fCount(m.workshopN)]), m.workshop),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          key: const ValueKey('monthSummaryNet'),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line, width: .5)),
          child: Row(
            children: [
              Expanded(child: Text(tr('الصافي'), style: TextStyle(fontSize: 17, color: c.value, fontWeight: FontWeight.w700))),
              Text(_money(m.net), textDirection: TextDirection.ltr, style: numberStyle(c, size: 22, weight: FontWeight.w600).copyWith(color: m.net < 0 && !NumMask.on ? negColor : c.value)),
            ],
          ),
        ),
        if (books && workshopOpen && m.advancesHeld > 0) ...[
          const SizedBox(height: 10),
          Text(
            tr('منها مدفوع مقدماً على طلبات لم تُسلَّم: {0} · ينتقل إلى المبيعات عند التسليم', [_money(m.advancesHeld)]),
            key: const ValueKey('monthAdvancesHeld'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.label),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          workshopOpen
              ? tx('الصافي = المبيعات − المشتريات + التبديل + الورشة', 'الصافي = المبيعات − المشتريات + الاستبدال + الورشة')
              : tx('الصافي = المبيعات − المشتريات + التبديل', 'الصافي = المبيعات − المشتريات + الاستبدال'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: c.label),
        ),
      ],
    );
  }
}


/// The lira market on the Saudi base shows the month in lira (owner, 2026-12-28).
String _money(double usd, {String sign = ''}) {
  if (!(HomeShop.saudi && !AppMarket.saudi)) return '$sign${LocalCur.money(usd)}';
  final s = DispCur.money(usd);
  // «ل.س» on the left of the number, «ل.س 255,827» (owner, 2026-12-30);
  // the sign stays with the number.
  final sym = DispCur.sym;
  if (DispCur.cur != DisplayCurrency.syp || Terms.english || !s.endsWith(' $sym')) return '$sign$s';
  return '$sym $sign${s.substring(0, s.length - sym.length - 1)}';
}
