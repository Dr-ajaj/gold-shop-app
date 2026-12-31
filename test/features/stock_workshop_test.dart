import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';

void main() {
  test('gold handed to a workshop leaves the stock and finished work comes back', () {
    final moves = [
      WorkshopMove.create(workshopId: 'w', date: '2026-12-31', kind: MoveKind.goldOut, karat: 21, weight: 10),
      WorkshopMove.create(workshopId: 'w', date: '2026-12-31', kind: MoveKind.workIn, karat: 21, weight: 3.5),
      WorkshopMove.create(workshopId: 'w', date: '2026-12-31', kind: MoveKind.goldOut, karat: 18, weight: 5),
    ];
    final line = stockLine(21, opening: 100, purchases: const [], sales: const [], tools: toolGramsOf(21, moves: moves));
    expect(line.toWorkshop, 10);
    expect(line.fromWorkshop, 3.5);
    expect(line.current, 93.5);
    expect(stockLine(24, opening: 7, purchases: const [], sales: const [], tools: toolGramsOf(24, moves: moves)).current, 7);
  });
}
