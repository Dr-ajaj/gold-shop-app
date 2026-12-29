// The workshop ↔ stock ↔ cash method of the Saudi base (owner, 2026-12-28):
// stock numbers, the cash drawer, the customer's debt and no double count.
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/period_chips.dart' show MonthMoney, monthMoney;
import 'package:gold_shop_app/features/settings/domain/cash_logic.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';
import 'package:gold_shop_app/features/workshop/workshop_books.dart';

const d1 = '2026-11-01', today = '2026-11-05'; // FakeBackend's clock: 2026-11-05

void main() {
  late FakeBackend b;
  late DataBackend d;
  late Customer cust;

  setUp(() async {
    HomeShop.saudi = true;
    b = FakeBackend(signedInAs: Role.owner, seed: false, showcase: true);
    b.features.openForDemo({Features.workshop, Features.customOrders, Features.repairs});
    d = DataBackend.fake(b);
    cust = await d.customers.add(Customer.create(name: 'أم خالد'));
  });
  tearDown(() => HomeShop.saudi = false);

  BranchStore s() => b.branches!;
  double stock(int k) => s().stockOf(s().main, k);
  ToolsCash cash(String day) => toolsCashOfDay(day, orders: b.ordersT.values, daySales: b.salesT.values.where((x) => x.date == day), moves: b.workshopMovesT.values);
  double drawer(String day) => expectedByBucket(b.salesT.values.where((x) => x.date == day), const [], (purchases: const [], scrap: const [], expenses: const []), cash(day))['usd_cash']!;

  Future<ShopOrder> deliver(ShopOrder o, DeliveryPay pay, {int? karat, double? weight, double? price, double? base}) => deliverOrder(
    order: b.ordersT[o.id]!,
    today: today,
    pay: pay,
    sales: d.sales,
    customers: d.customers,
    orders: d.orders,
    branches: b.branches,
    karat: karat,
    weight: weight,
    price: price,
    basePerGram: base,
  );

  group('workshops', () {
    test('gold out leaves the stock, work in comes back, the loss stays on the statement', () async {
      final w = await d.workshops.saveWorkshop(Workshop.create(name: 'ورشة النور', lossRate: 0.085));
      await d.workshops.addMove(WorkshopMove.create(workshopId: w.id, date: d1, kind: MoveKind.goldOut, karat: 21, weight: 10));
      expect(stock(21), -10);
      final calc = workInCalc(weight: 9, lossRate: .085, wageRate: 2, basis: WageBasis.received, unit: WageUnit.usd);
      await d.workshops.addMove(WorkshopMove.create(workshopId: w.id, date: today, kind: MoveKind.workIn, karat: 21, weight: 9, loss: calc.loss, wage: calc.wage, amount: 10, lossRate: .085, wageRate: 2, wageBasis: WageBasis.received));
      expect(stock(21), -1);
      expect(s().tools(21, null), (out: 10.0, back: 9.0, repair: 0.0));
      // Same sums without a branch store (a shop with one branch in previews).
      expect(toolGramsOf(21, moves: b.workshopMovesT.values, orders: b.ordersT.values), s().tools(21, null));
      // 10 − (9 + 0.765) still held by the workshop.
      expect(WorkshopBalance.of(b.workshopMovesT.values).gold, closeTo(.235, 1e-9));
      final line = stockLine(21, opening: 0, purchases: const [], sales: const [], tools: s().tools(21, null));
      expect(line.current, -1);
      expect(s().movements(null).map((m) => m.kind), containsAll([MovementKind.workshopOut, MovementKind.workshopIn]));
    });

    test('cash wages leave the drawer, gold wages do not', () async {
      final w = await d.workshops.saveWorkshop(Workshop.create(name: 'ورشة'));
      await d.workshops.addMove(WorkshopMove.create(workshopId: w.id, date: today, kind: MoveKind.workIn, karat: 21, weight: 5, wage: 30, amount: 20));
      await d.workshops.addMove(WorkshopMove.create(workshopId: w.id, date: today, kind: MoveKind.wagePaid, amount: 10));
      await d.workshops.addMove(WorkshopMove.create(workshopId: w.id, date: today, kind: MoveKind.wagePaid, amount: .5, wageUnit: WageUnit.gold));
      expect(cash(today).wagesOut, 30);
      expect(drawer(today), -30);
      expect(drawer(d1), 0);
    });
  });

  group('custom orders', () {
    Future<ShopOrder> take({double deposit = 100, double price = 500}) =>
        d.orders.save(ShopOrder.create(kind: OrderKind.custom, date: d1, title: 'خاتم', customerId: cust.id, karat: 21, weight: 5, deposit: deposit, price: price));

    test('the upfront money is held, the delivery sells, nothing is counted twice', () async {
      final o = await take();
      // Order day: the money is in the drawer, held for the customer; the
      // month counts it under «الورشة» until delivery.
      expect(drawer(d1), 100);
      var m = monthMoney(sales: b.salesT.values, purchases: const [], orders: b.ordersT.values, ym: '2026-11');
      expect((m.sales, m.workshop, m.advancesHeld, m.net), (0.0, 100.0, 100.0, 100.0));

      final x = await deliver(o, DeliveryPay.now, weight: 5.2, karat: 21, price: 520, base: 80);
      final sale = b.salesT[x.saleId]!;
      expect((x.status, x.deliveredOn, x.weight), (OrderStatus.delivered, today, 5.2));
      expect((sale.weight, sale.karat, sale.receivedUsd, sale.debtUsd, sale.price, sale.customerId), (5.2, 21, 520.0, 0.0, 80.0, cust.id));
      expect(stock(21), -5.2);
      expect(s().movements(null).single.kind, MovementKind.orderSale);
      // Delivery day: only what was paid then.
      expect(drawer(today), 420);
      expect(drawer(d1), 100);
      // The month: the sale holds all of it; the deposit is not added again.
      m = monthMoney(sales: b.salesT.values, purchases: const [], orders: b.ordersT.values, ym: '2026-11');
      expect((m.sales, m.workshop, m.advancesHeld, m.net), (520.0, 0.0, 0.0, 520.0));
    });

    test('paid upfront in one month, delivered the next: counted once, in the sale', () async {
      final o = await d.orders.save(ShopOrder.create(kind: OrderKind.custom, date: '2026-10-20', title: 'خاتم', customerId: cust.id, karat: 21, weight: 5, deposit: 100, price: 500));
      MonthMoney month(String ym) => monthMoney(sales: b.salesT.values.where((x) => x.date.startsWith(ym)), purchases: const [], orders: b.ordersT.values, ym: ym);
      expect((month('2026-10').workshop, month('2026-11').workshop), (100.0, 0.0));
      await deliver(o, DeliveryPay.now);
      expect((month('2026-10').workshop, month('2026-10').net), (0.0, 0.0));
      expect((month('2026-11').sales, month('2026-11').workshop, month('2026-11').net), (500.0, 0.0, 500.0));
    });

    test('the rest on account is the customer\'s debt', () async {
      final o = await take();
      final x = await deliver(o, DeliveryPay.onAccount);
      final sale = b.salesT[x.saleId]!;
      expect((sale.receivedUsd, sale.debtUsd), (100.0, 400.0));
      expect(drawer(today), 0);
      final debts = await d.customers.watchDebts(cust.id).first;
      expect(debts.single.amountUsd, 400);
      final bal = (await d.customers.watchBalances().first).single;
      expect(bal.balanceUsd, 400);
    });

    test('paid in full upfront: nothing left at delivery', () async {
      final o = await take(deposit: 500);
      expect((o.paidInFull, o.remaining), (true, 0.0));
      final x = await deliver(o, DeliveryPay.onAccount); // nothing left: no debt
      expect(b.salesT[x.saleId]!.debtUsd, 0);
      expect(drawer(today), 0);
      expect(drawer(d1), 500);
    });

    test('refusals before anything is saved', () async {
      final o = await d.orders.save(ShopOrder.create(kind: OrderKind.custom, date: d1, title: 'سلسلة', karat: 21, weight: 3, deposit: 50, price: 200));
      await expectLater(deliver(o, DeliveryPay.onAccount), throwsA(isA<DataException>())); // no customer
      await expectLater(deliver(o, DeliveryPay.now, price: 40), throwsA(isA<DataException>())); // less than paid
      expect(b.salesT, isEmpty);
      final x = await deliver(o, DeliveryPay.now);
      await expectLater(d.orders.delete(x.id), throwsA(isA<DataException>())); // its sale goes first
      await d.sales.delete(x.saleId!);
      await d.orders.delete(x.id);
      expect(stock(21), 0);
    });
  });

  group('repairs', () {
    test('the piece is not stock, shop gold is, the fee goes to the drawer', () async {
      final o = await d.orders.save(ShopOrder.create(kind: OrderKind.repair, date: d1, title: 'إسوارة', customerId: cust.id, karat: 21, weight: 12, price: 10, deposit: 5, addedKarat: 21, addedWeight: 1.5, addedCharge: 120));
      expect(stock(21), -1.5);
      expect((o.total, o.remaining), (130.0, 125.0));
      expect(s().movements(null).single.kind, MovementKind.repairGold);
      expect(drawer(d1), 5);
      final x = await deliver(o, DeliveryPay.now);
      expect((x.paidOnDelivery, x.debtId, b.salesT.isEmpty), (125.0, null, true));
      expect(drawer(today), 125);
      final m = monthMoney(sales: const [], purchases: const [], orders: b.ordersT.values, ym: '2026-11');
      expect((m.workshop, m.workshopN, m.advancesHeld), (130.0, 1, 0.0));
    });

    test('the rest on account is a debt of the customer', () async {
      final o = await d.orders.save(ShopOrder.create(kind: OrderKind.repair, date: d1, title: 'حلق', customerId: cust.id, price: 20, deposit: 5));
      final x = await deliver(o, DeliveryPay.onAccount);
      expect(x.debtId, isNotNull);
      expect(b.customerDebtsT[x.debtId]!.amountUsd, 15);
      expect(drawer(today), 0);
    });
  });

  group('server rows', () {
    test('Dar Dahab sends its order rows as before', () {
      HomeShop.saudi = false;
      final row = ShopOrder.create(kind: OrderKind.custom, date: d1, title: 'x').toRow('s');
      expect(row.keys.toSet().intersection(ShopOrder.v197Columns), isEmpty);
      expect(FakeBackend(signedInAs: Role.owner).branches, isNull); // no workshop stock in Dar Dahab
    });

    test('an older server takes the row without the new columns only when nothing is lost', () {
      final empty = ShopOrder.create(kind: OrderKind.custom, date: d1, title: 'x').toRow('s');
      expect(ShopOrder.v197Columns.every(empty.containsKey), isTrue);
      expect(ShopOrder.rowForOldServer(empty)!.keys.toSet().intersection(ShopOrder.v197Columns), isEmpty);
      final gold = ShopOrder.create(kind: OrderKind.repair, date: d1, title: 'x', addedKarat: 21, addedWeight: 1).toRow('s');
      expect(ShopOrder.rowForOldServer(gold), isNull);
      final back = ShopOrder.fromRow({...gold, 'id': 'a', 'delivered_on': '2026-11-05T00:00:00'});
      expect((back.addedKarat, back.addedWeight, back.deliveredOn), (21, 1.0, '2026-11-05'));
    });
  });
}
