import 'package:gold_core/gold_core.dart';
import 'package:test/test.dart';

void main() {
  setUp(() {
    Terms.saudi = Terms.englishChosen = true;
    Terms.dictionary = const {'{0} عملية': '{0|sale|sales}', 'من {0} إلى {1}': 'From {0} to {1}', 'العميل': 'Customer'};
  });
  tearDown(() {
    Terms.saudi = Terms.englishChosen = false;
    Terms.dictionary = const {};
  });

  test('English with its values; a number takes the word that fits', () {
    expect(tr('من {0} إلى {1}', [1, 2]), 'From 1 to 2');
    expect(tr('{0} عملية', [1]), '1 sale');
    expect(tr('{0} عملية', [31]), '31 sales');
    expect(tx('الزبون', 'العميل'), 'Customer');
    expect(tr('نص بلا ترجمة'), 'نص بلا ترجمة');
  });

  test('another shop never shows English', () {
    Terms.saudi = false;
    expect(tx('الزبون', 'العميل'), 'الزبون');
    expect(tr('{0} عملية', [3]), '3 عملية');
  });

  test('files are made in Arabic, also after a wait', () async {
    await Terms.inArabic(() async {
      expect(tr('العميل'), 'العميل');
      await Future<void>.delayed(Duration.zero);
      expect(tx('الزبون', 'العميل'), 'العميل');
      expect(monthsAr.first, 'يناير');
    });
    expect(monthsAr.first, 'January');
  });

  test('readings in English', () {
    expect(numWords(0), 'zero');
    expect(numWords(1), 'one');
    expect(numWords(21), 'twenty-one');
    expect(numWords(105), 'one hundred and five');
    expect(numWords(2100), 'two thousand one hundred');
    expect(numWords(3005), 'three thousand and five');
    expect(weightWords(4.31), 'Four grams and three hundred and ten milligrams');
    expect(weightWords(1), 'One gram');
    expect(weightWords(0), 'Zero');
    expect(dayUnit(1), 'day');
    expect(dayUnit(12), 'days');
  });
}
