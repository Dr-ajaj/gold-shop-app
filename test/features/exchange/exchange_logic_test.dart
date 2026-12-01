import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/exchange/exchange_logic.dart';

void main() {
  test('new piece heavier: all old gold at screen price', () {
    final c = exchangeCalc(oldWeight: 5, screenBuy: 100, newWeight: 8, newPrice: 900);
    expect(c.hasExcess, isFalse);
    expect(c.oldValue, 500);
    expect(c.difference, 400);
  });

  test('old gold heavier: excess at the typed lower price, refund', () {
    final c = exchangeCalc(oldWeight: 10, screenBuy: 100, newWeight: 6, newPrice: 650, excessPerGram: 80);
    expect(c.matchedValue, 600);
    expect(c.excessGrams, 4);
    expect(c.excessValue, 320);
    expect(c.difference, 650 - 920);
  });

  test('records: linked sale + purchase, drawer gets only the difference', () {
    final c = exchangeCalc(oldWeight: 10, screenBuy: 100, newWeight: 6, newPrice: 650, excessPerGram: 80);
    final r = buildExchange(date: '2026-12-01', oldKarat: 18, oldWeight: 10, newKarat: 21, newWeight: 6, newBasePerGram: 105, calc: c);
    expect(r.sale.exchangeId, r.purchase.exchangeId);
    expect(r.purchase.total, 920);
    expect(r.sale.receivedUsd, 650);
    expect(r.sale.payments.single.isChange, isTrue);
    expect(r.sale.payments.single.amount, 270);
  });

  test('missing karat price converts from 24K', () {
    const ps = PricesState(gold: {24: KaratPrice(usdBuy: 120, usdSell: 124)});
    expect(gramPrice(ps, 18, Side.buy), 90);
  });
}
