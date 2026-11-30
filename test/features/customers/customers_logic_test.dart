import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_logic.dart';

CustomerBalance cb(String n, String p, double debt, double paid) =>
    CustomerBalance(customer: Customer.create(name: n, phone: p), debtUsd: debt, paidUsd: paid, salesCount: 1);

void main() {
  final all = [cb('أبو خالد', '0933123456', 0, 0), cb('أم سامر', '0944765432', 100, 0)];
  test('search by name or phone digits (arabic digits too)', () {
    expect(filterCustomers(all, 'سامر').single.customer.name, 'أم سامر');
    expect(filterCustomers(all, '٠٩٣٣').single.customer.name, 'أبو خالد');
    expect(filterCustomers(all, ''), hasLength(2));
  });
  test('owed total ignores settled customers', () => expect(totalOwed([...all, cb('x', '', 50, 80)]), 100));
  test('validation and wa phone', () {
    expect(validateCustomer('', ''), isNotNull);
    expect(validateCustomer('a', '123'), isNotNull);
    expect(validateCustomer('a', ''), isNull);
    expect(waPhone('0933 123 456'), '963933123456');
  });
  test('debt remaining after partial payment', () {
    final s = Sale(id: 's', date: 'd', karat: 21, price: 1, weight: 1, receivedUsd: 1, debtUsd: 100);
    expect(Debt(sale: s, paidUsd: 40).remainingUsd, 60);
    expect(Debt(sale: s, paidUsd: 100).isPaid, isTrue);
  });
}
