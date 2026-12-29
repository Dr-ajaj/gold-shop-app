/// How «الورشة» reaches the shop's books on the Saudi base (owner's method,
/// 2026-12-28). Dar Dahab never calls any of this.
///
/// * Workshops: gold handed over leaves the stock, finished work received
///   comes back in (`BranchStore.tools`); wages paid in cash leave the cash
///   drawer ([toolsCashOfDay]); wages in gold stay on the statement.
/// * Custom orders: what is paid upfront goes into the drawer on the day the
///   order is taken, held for the customer (not income). Delivering records
///   the sale with the delivered weight and karat at the agreed price
///   ([deliverOrder]): the stock goes down by that weight, the upfront money
///   is part of the sale, and the rest is paid now or left as the customer's
///   debt.
/// * Repairs: the customer's piece is never stock. The fee goes into the
///   drawer (upfront, then the rest at delivery, or the rest as a debt).
///   Shop gold added to a repair leaves the stock and is charged on top.
library;

import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/cash_logic.dart';

/// Workshop money through the cash drawer on [day]: [orders] of both kinds,
/// the day's [daySales] and every workshop [moves].
ToolsCash toolsCashOfDay(String day, {Iterable<ShopOrder> orders = const [], Iterable<Sale> daySales = const [], Iterable<WorkshopMove> moves = const []}) {
  var advIn = 0, applied = 0, repairs = 0, wages = 0; // cents
  int c(double usd) => (usd * 100).round();
  final sold = {for (final s in daySales) if (s.counts && s.date == day) s.id};
  for (final o in orders) {
    if (o.deletedAt != null) continue;
    if (o.date == day) advIn += c(o.deposit);
    if (o.deliveredOn != day) continue;
    if (o.kind == OrderKind.custom && o.saleId != null && sold.contains(o.saleId)) applied += c(o.deposit);
    if (o.kind == OrderKind.repair) repairs += c(o.paidOnDelivery);
  }
  for (final m in moves) {
    if (m.deletedAt != null || m.date != day || m.wageUnit != WageUnit.usd) continue;
    if (m.kind == MoveKind.wagePaid || m.kind == MoveKind.workIn) wages += c(m.amount);
  }
  return ToolsCash(advancesIn: advIn / 100, advancesApplied: applied / 100, repairsPaid: repairs / 100, wagesOut: wages / 100);
}

/// Paid upfront and still held for [customerId] on orders not delivered yet.
List<ShopOrder> openOrdersOf(String customerId, Iterable<ShopOrder> orders) =>
    [for (final o in orders) if (o.deletedAt == null && o.customerId == customerId && o.status != OrderStatus.delivered) o];

/// The rest at delivery: collected now, or left on the customer's account.
enum DeliveryPay { now, onAccount }

/// Delivers [order] (Saudi base): a custom order gets its sale ([karat],
/// [weight] delivered, [price] the agreed total, [basePerGram] the day's gold
/// price for the sale's profit; total ÷ weight when unknown); a repair has its
/// rest collected or left as a debt. Returns the order as saved.
///
/// Throws [DataException] before anything is saved when the numbers do not
/// fit.
Future<ShopOrder> deliverOrder({
  required ShopOrder order,
  required String today,
  required DeliveryPay pay,
  required SalesRepository sales,
  required CustomersRepository customers,
  required OrdersRepository orders,
  BranchStore? branches,
  int? karat,
  double? weight,
  double? price,
  double? basePerGram,
}) async {
  if (order.status == OrderStatus.delivered) throw const DataException('invalid', 'تم التسليم من قبل');
  final custom = order.kind == OrderKind.custom;
  final total = custom ? (price ?? order.price) : order.total;
  final deposit = order.deposit;
  if (custom) {
    final w = weight ?? order.weight, k = karat ?? order.karat;
    if (k == null || !(w > 0)) throw DataException('invalid', tx('أدخل الوزن المسلَّم', 'أدخل الوزن المسلَّم'));
    if (!(total > 0)) throw DataException('invalid', tx('أدخل السعر المتفق', 'أدخل السعر المتفق عليه'));
  }
  if (deposit > total + 0.005) throw DataException('invalid', tr('المدفوع مقدماً أكبر من السعر'));
  final rest = total > deposit ? total - deposit : 0.0;
  final onAccount = pay == DeliveryPay.onAccount && rest > 0;
  if (onAccount && order.customerId == null) throw DataException('invalid', tx('اختر الزبون ليُسجَّل الباقي على حسابه', 'اختر العميل ليُسجَّل المتبقي على حسابه'));
  final paidNow = onAccount ? 0.0 : rest;

  if (!custom) {
    String? debtId;
    if (onAccount) {
      final d = await customers.addDebt(CustomerDebt.create(customerId: order.customerId!, date: today, amountUsd: rest, note: '${tx('تصليح', 'إصلاح')}: ${order.title}'));
      debtId = d.id;
    }
    return orders.save(order.copyWith(status: OrderStatus.delivered, deliveredOn: () => today, paidOnDelivery: paidNow, debtId: () => debtId));
  }

  final k = karat ?? order.karat!, w = weight ?? order.weight;
  final drawer = cashDrawer;
  PaymentLine line(double usd) => PaymentLine(method: drawer.method, currency: drawer.currency, amount: drawer.amount(usd), perUsd: drawer.currency.ownRate ? drawer.rate : null);
  final base = basePerGram != null && basePerGram > 0 ? basePerGram : total / w;
  final sale = await sales.add(Sale(
    id: newId(),
    date: today,
    karat: k,
    price: base,
    weight: w,
    // The upfront money is part of the sale; the cash close takes it off
    // again on this day, since it came into the drawer when it was paid.
    receivedUsd: deposit + paidNow,
    payments: [if (deposit > 0) line(deposit), if (paidNow > 0) line(paidNow)],
    customerId: order.customerId,
    debtUsd: onAccount ? rest : 0,
    note: '${tr('طلب تفصيل')}: ${order.title}',
  ));
  // The sale belongs to the order's branch, whatever the screen shows.
  if (branches != null) branches.assign(sale.id, branches.of(order.id));
  return orders.save(order.copyWith(
    status: OrderStatus.delivered,
    karat: () => k,
    weight: w,
    price: total,
    saleId: () => sale.id,
    deliveredOn: () => today,
    paidOnDelivery: paidNow,
  ));
}
