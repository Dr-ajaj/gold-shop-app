import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/features/sales/sale_form_logic.dart';

void main() {
  test('أجرة الورشة بالدولار بتتحول لغرامات (÷ سعر الغرام)', () {
    expect(feeToGrams(5, 107, true), closeTo(0.046729, 1e-6));
    expect(feeToGrams(0.085, 107, false), 0.085);
    expect(feeToGrams(5, 0, true).isNaN, isTrue);
  });

}
