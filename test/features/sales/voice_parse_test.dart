import 'package:flutter_test/flutter_test.dart';
import 'package:gold_core/gold_core.dart';
import 'package:gold_shop_app/features/sales/voice/voice_parse.dart';

void main() {
  void check(String said, {int? karat, double? weight, double? amount, String? name, Currency? currency, String customer = ''}) {
    final v = parseVoiceSale(said);
    expect(v.karat, karat, reason: '$said: karat');
    expect(v.weight, weight, reason: '$said: weight');
    expect(v.amount, amount, reason: '$said: amount');
    if (name != null) expect(v.name, name, reason: '$said: name');
    expect(v.currency, currency, reason: '$said: currency');
    expect(v.customer, customer, reason: '$said: customer');
  }

  test('formal Arabic', () {
    check('خاتم عيار 21 وزنه ثلاثة غرامات ونصف واستلمت 450 دولاراً', karat: 21, weight: 3.5, amount: 450, name: 'خاتم', currency: Currency.usd);
    check('أسوارة عيار ثمانية عشر وزنها 12.4 بسعر 1100 دولار', karat: 18, weight: 12.4, amount: 1100, name: 'أسوارة', currency: Currency.usd);
  });
  test('colloquial, any order', () {
    check('استلمت خمسمية دولار وزن اربع غرام وربع عيار واحد وعشرين محبس', karat: 21, weight: 4.25, amount: 500, name: 'محبس', currency: Currency.usd);
    check('طقم 21 وزن تلاتة فاصلة سبعة بميتين وخمسين دولار للزبون ابو خالد', karat: 21, weight: 3.7, amount: 250, currency: Currency.usd, customer: 'ابو خالد');
    check('حلق عيار ٢١ وزن ٢٫٥ غرام سعرو ٣٠٠', karat: 21, weight: 2.5, amount: 300, name: 'حلق');
  });
  test('Syrian pounds with thousands', () {
    check('سلسال عيار 21 وزن 5 غرام واستلمت مليون ليرة سورية', karat: 21, weight: 5, amount: 1000000, name: 'سلسال', currency: Currency.syp);
    check('خاتم وزن 3 بسعر 450 الف ليرة', weight: 3, amount: 450000, name: 'خاتم', currency: Currency.syp);
  });
  test('English', () {
    check('ring karat 21 weight 3.5 paid 450 dollars', karat: 21, weight: 3.5, amount: 450, name: 'ring', currency: Currency.usd);
  });
  test('nothing usable', () {
    expect(parseVoiceSale('مرحبا كيف الحال').isEmpty, isTrue);
  });
  test('customer match', () {
    const all = [('1', 'أبو خالد'), ('2', 'أم سامر'), ('3', 'خالد الأحمد')];
    expect(voiceCustomer('ابو خالد', all), '1');
    expect(voiceCustomer('ام سامر', all), '2');
    expect(voiceCustomer('خالد', all), isNull); // two of them
    expect(voiceCustomer('', all), isNull);
  });
}
