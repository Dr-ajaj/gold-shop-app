import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';

void main() {
  group('workInCalc (حسبة عبد الرحمن)', () {
    test('10 g at 0.085 → loss 0.85, owed 10.85', () {
      final r = workInCalc(weight: 10, lossRate: 0.085, wageRate: 0, basis: WageBasis.received, unit: WageUnit.usd);
      expect(r.loss, 0.85);
      expect(r.owed, 10.85);
      expect(r.wage, 0);
    });

    test('wage on the received weight or with the loss, dollars or gold', () {
      final usd = workInCalc(weight: 10, lossRate: 0.085, wageRate: 2, basis: WageBasis.received, unit: WageUnit.usd);
      expect(usd.wage, 20);
      final usdLoss = workInCalc(weight: 10, lossRate: 0.085, wageRate: 2, basis: WageBasis.withLoss, unit: WageUnit.usd);
      expect(usdLoss.wage, 21.7);
      final gold = workInCalc(weight: 10, lossRate: 0.1, wageRate: 0.05, basis: WageBasis.withLoss, unit: WageUnit.gold);
      expect(gold.loss, 1);
      expect(gold.wage, 0.55);
    });

    test('bad input gives NaN', () {
      final r = workInCalc(weight: 10, lossRate: -1, wageRate: 0, basis: WageBasis.received, unit: WageUnit.usd);
      expect(r.loss.isNaN, isTrue);
    });
  });

  group('WorkshopBalance', () {
    WorkshopMove mv(MoveKind k, {double weight = 0, double loss = 0, double wage = 0, double amount = 0, WageUnit unit = WageUnit.usd}) =>
        WorkshopMove.create(workshopId: 'w', date: '2026-12-17', kind: k, karat: 21, weight: weight, loss: loss, wage: wage, amount: amount, wageUnit: unit);

    test('gold out then work in with loss', () {
      final b = WorkshopBalance.of([mv(MoveKind.goldOut, weight: 20), mv(MoveKind.workIn, weight: 10, loss: 0.85)]);
      expect(b.gold, 9.15);
      expect(b.settled, isFalse);
    });

    test('wages paid in full at pickup leave nothing owed', () {
      final b = WorkshopBalance.of([mv(MoveKind.workIn, weight: 10, loss: 0.85, wage: 20, amount: 20)]);
      expect(b.wage, 0);
      expect(b.gold, -10.85);
    });

    test('gold wages kept apart from dollar wages', () {
      final b = WorkshopBalance.of([
        mv(MoveKind.workIn, weight: 10, wage: 0.55, unit: WageUnit.gold),
        mv(MoveKind.workIn, weight: 5, wage: 10),
        mv(MoveKind.wagePaid, amount: 0.05, unit: WageUnit.gold),
      ]);
      expect(b.wageGold, 0.5);
      expect(b.wage, 10);
    });

    test('old rows (no unit) stay in dollars', () {
      final m = WorkshopMove.fromRow({'id': 'x', 'workshop_id': 'w', 'date': '2026-12-01', 'kind': 'in', 'weight': 10, 'loss': 1, 'wage': 5});
      expect(m.wageUnit, WageUnit.usd);
      expect(WorkshopBalance.of([m]).wage, 5);
    });
  });

  group('server without v150', () {
    test('a dollar move drops the new columns', () {
      final row = mv0(WageUnit.usd).toRow('s');
      final old = workshopRowForOldServer(row)!;
      expect(old.keys.toSet().intersection(workshopV150Columns), isEmpty);
      expect(old['wage'], 20);
    });
    test('a gold-wage move is not sent without them', () {
      expect(workshopRowForOldServer(mv0(WageUnit.gold).toRow('s')), isNull);
    });
    test('a workshop row drops its settings', () {
      final w = Workshop.create(name: 'باولا', lossRate: 0.085, wageUnit: WageUnit.gold);
      expect(workshopRowForOldServer(w.toRow('s'))!.containsKey('loss_rate'), isFalse);
    });
  });
}

WorkshopMove mv0(WageUnit u) => WorkshopMove.create(
  workshopId: 'w',
  date: '2026-12-17',
  kind: MoveKind.workIn,
  karat: 21,
  weight: 10,
  loss: 0.85,
  wage: 20,
  wageUnit: u,
  lossRate: 0.085,
  wageRate: 2,
  wageBasis: WageBasis.received,
);
