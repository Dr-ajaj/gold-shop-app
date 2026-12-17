import 'package:gold_core/gold_core.dart';
import 'package:test/test.dart';

// Sales of the reference PDF dardahab_2026-11-01_2026-11-05.
const pdfSales = [
  SaleInput(price: 110.5, weight: 4.31, received: 535),
  SaleInput(price: 110.5, weight: 4.31, received: 535),
  SaleInput(price: 110, weight: 5.10, received: 650),
  SaleInput(price: 116.5, weight: 5.20, received: 650),
];

void main() {
  group('calc — PDF figures', () {
    test('sale 110.5 / 4.31 / 535', () {
      final c = calc(110.5, 4.31, 535, 0);
      expect(f2(c.base), '476.25');
      expect(f2(c.grossUSD), '58.75');
      expect(f4(c.sellPerGram), '124.1299');
      expect(f4(c.markupPerGram), '13.6299');
      expect(f4(c.net), '0.5316');
      // raw doubles identical to the JS page
      expect(c.base, 476.25499999999994);
      expect(c.grossUSD, 58.74500000000006);
      expect(c.net, 0.5316289592760186);
    });
    test('sales 3 and 4 nets', () {
      expect(f4(pdfSales[2].calc_.net), '0.8091');
      expect(f4(pdfSales[3].calc_.net), '0.3794');
    });
    test('4-sale totals', () {
      final t = totals(pdfSales);
      expect(t.count, 4);
      expect(f2(t.weight), '18.92');
      expect(t.weight, 18.92);
      expect(f2(t.received), '2370.00');
      expect(f2(t.base), '2119.31');
      expect(f2(t.profit), '250.69');
      expect(f4(t.net), '2.2517');
    });
    test('fee case', () {
      final c = calc(110.5, 4.31, 535, 0.05);
      expect(c.fee, 0.05);
      expect(f4(c.feeGrams), '0.2155');
      expect(f4(c.net), '0.3161');
      expect(c.net, 0.3161289592760186);
      // missing / non-positive / NaN fee → 0
      for (final f in [null, 0.0, -1.0, double.nan]) {
        final z = calc(110.5, 4.31, 535, f);
        expect(z.fee, 0);
        expect(z.feeGrams, 0);
        expect(z.net, z.grossGrams);
      }
    });
    test('sumWeights uses integer centi-grams', () {
      expect(sumWeights([0.1, 0.2]), 0.3);
      expect(0.1 + 0.2 == 0.3, isFalse);
    });
  });

  group('weight readings', () {
    final ww = <num, String>{
      0: 'صفر',
      0.01: 'سانتي واحد',
      0.02: 'سانتيان',
      0.05: 'خمسة سانتي',
      0.31: 'واحد وثلاثون سانتي',
      1: 'غرام واحد',
      1.5: 'غرام واحد وخمسون سانتي',
      2: 'غرامان',
      2.02: 'غرامان وسانتيان',
      3: 'ثلاثة غرامات',
      4.31: 'أربعة غرامات وواحد وثلاثون سانتي',
      5.1: 'خمسة غرامات وعشرة سانتي',
      10: 'عشرة غرامات',
      10.99: 'عشرة غرامات وتسعة وتسعون سانتي',
      11: 'أحد عشر غراماً',
      12.5: 'اثنا عشر غراماً وخمسون سانتي',
      18.92: 'ثمانية عشر غراماً واثنان وتسعون سانتي',
      21.01: 'واحد وعشرون غراماً وسانتي واحد',
      100: 'مئة غرام',
      101: 'مئة وواحد غراماً',
      111.11: 'مئة وأحد عشر غراماً وأحد عشر سانتي',
      200: 'مئتان غرام',
      1000: 'ألف غرام',
      1234.56: 'ألف ومئتان وأربعة وثلاثون غراماً وستة وخمسون سانتي',
      3000: 'ثلاثة آلاف غرام',
      11000: 'أحد عشر ألف غرام',
      25000: 'خمسة وعشرون ألف غرام',
      0.004: 'صفر',
      0.005: 'سانتي واحد',
      4.305: 'أربعة غرامات وواحد وثلاثون سانتي',
    };
    ww.forEach((g, s) => test('$g', () => expect(weightWords(g), s)));
    test('numWords', () {
      final nw = <num, String>{
        0: 'صفر', 12: 'اثنا عشر', 21: 'واحد وعشرون', 110: 'مئة وعشرة', //
        999: 'تسعمئة وتسعة وتسعون', 1001: 'ألف وواحد', 2500: 'ألفان وخمسمئة',
        10000: 'عشرة آلاف', 12345: 'اثنا عشر ألف وثلاثمئة وخمسة وأربعون',
        100000: 'مئة ألف', 999999: 'تسعمئة وتسعة وتسعون ألف وتسعمئة وتسعة وتسعون',
      };
      nw.forEach((n, s) => expect(numWords(n), s, reason: '$n'));
    });
  });

  group('parseNum', () {
    final ok = <String, double>{
      '4.31': 4.31, '٤٫٣١': 4.31, '۴.۳۱': 4.31, '4,31': 4.31, '4،31': 4.31, //
      '  12 ': 12.0, '5.': 5.0, '.5': 0.5, '-2.5': -2.5, '١٢٣': 123.0,
      '0': 0.0, '00.10': 0.1, ' 1 2 ': 12.0,
    };
    ok.forEach((s, v) => test('"$s"', () => expect(parseNum(s), v)));
    for (final s in ['', '.', '-', '-.', '1.2.3', 'abc', '1e5', null]) {
      test('invalid "$s"', () => expect(parseNum(s).isNaN, isTrue));
    }
  });

  group('payments', () {
    const rate = 154.75;
    final lines = [
      const PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 100),
      const PaymentLine(method: PayMethod.shamcash, currency: Currency.syp, amount: 928.50),
    ];
    test('100 USD cash + 928.50 SYP shamcash @154.75 = 106.00', () {
      expect(f2(receivedUSD(lines, rate)), '106.00');
    });
    test('with 1 USD change = 105.00', () {
      final withChange = [
        ...lines,
        const PaymentLine(method: PayMethod.change, currency: Currency.usd, amount: 1),
      ];
      expect(f2(receivedUSD(withChange, rate)), '105.00');
      expect(
        paymentsText(withChange, rate, LiraMode.newLira, withTotal: true),
        '100.00 \$ كاش + 928.5 ل.س جديدة شام كاش (≈ 6.00 \$ على سعر 154.75) − 1.00 \$ الباقي للزبون = 105.00 \$',
      );
    });
    test('json round trip + legacy sham key', () {
      final j = lines[1].toJson();
      expect(j, {'m': 'shamcash', 'cur': 'SYP', 'amt': 928.5});
      expect(
          PaymentLine.fromJson({'m': 'sham', 'cur': 'SYP', 'amt': 1}).method, PayMethod.shamcash);
    });
    test('legacy sale without lines = one cash line', () {
      expect(receivedUSD(salePayments(null, 535), rate), 535);
    });
    test('validation', () {
      expect(validatePayments(lines, null), 'أدخل سعر السوق للّيرة');
      expect(validatePayments(lines, rate), isNull);
      expect(
        validatePayments(
            [const PaymentLine(method: PayMethod.change, currency: Currency.usd, amount: 1)], rate),
        'أدخل المبلغ المستلم',
      );
    });
  });

  group('SYP display', () {
    test('fmtL matches JS toLocaleString(en-US, max 2 dp)', () {
      final v = <num, String>{
        0: '0', 1: '1', 928.5: '928.5', 154.75: '154.75', 1234567.891: '1,234,567.89', //
        0.005: '0.01', 0.015: '0.02', 1.005: '1.01', 2.675: '2.68', 16000: '16,000',
        -1234.5: '-1,234.5', 999.999: '1,000', 10000000: '10,000,000',
      };
      v.forEach((n, s) => expect(fmtL(n), s, reason: '$n'));
    });
    test('old = new × 100 (JS Math.round)', () {
      expect(fmtOldL(928.5), '92,850');
      expect(fmtOldL(154.75), '15,475');
      expect(oldLiraOf(1.005), 100);
      expect(fmtOldL(1234567.891), '123,456,789');
      expect(liraText(928.5, LiraMode.both), '928.5 ل.س جديدة · 92,850 قديمة');
      expect(liraText(928.5, LiraMode.oldLira), '92,850 ل.س قديمة');
    });
    test('toFixed parity', () {
      expect(f2(476.255), '476.25');
      expect(f2(58.745), '58.74');
      expect(f2(0.125), '0.13');
      expect(f2(-0.125), '-0.13');
      expect(f2(1.005), '1.00');
      expect(f4(2.25165), '2.2517');
      expect(f2(double.nan), '0.00');
      expect(sg(0.00001), '0.0000');
      expect(sg(1.5), '+1.5000');
      expect(sg(-0.25), '-0.2500');
      expect(fInt(1234567.5), '1,234,568');
    });
  });

  group('prices', () {
    test('SYP gram = USD gram × Telegram dollar rate', () {
      const p = GoldPrices(
        byKarat: {21: KaratPrice(usdBuy: 110.5, usdSell: 112)},
        usd: FxRate(buy: 154.25, sell: 154.75),
      );
      expect(p.usdPerGram(21, Side.sell), 112);
      expect(p.sypPerGram(21, Side.sell), 112 * 154.75);
      expect(p.sypPerGram(21, Side.buy, convSide: Side.buy), 110.5 * 154.25);
      expect(p.usdPerGram(18, Side.buy), isNull);
      expect(karats, [24, 22, 21, 18, 14]);
    });
    test('official authority lira gram wins over USD × rate (24/21/18)', () {
      const p = GoldPrices(
        byKarat: {
          21: KaratPrice(usdBuy: 103, usdSell: 105, sypBuy: 16350, sypSell: 16650),
          22: KaratPrice(usdBuy: 106, usdSell: 108),
        },
        usd: FxRate(buy: 118.5, sell: 119),
      );
      expect(p.sypPerGram(21, Side.sell), 16650);
      expect(p.sypPerGram(21, Side.buy, convSide: Side.buy), 16350);
      expect(p.sypPerGram(22, Side.sell), 108 * 119);
      final j = p.byKarat[21]!.toJson();
      final back = KaratPrice.fromJson(j);
      expect(back.sypSell, 16650);
      expect(KaratPrice.fromJson(p.byKarat[22]!.toJson()).sypSell, isNull);
      expect(p.byKarat[22]!.toJson().containsKey('sypBuy'), isFalse);
    });
    test('sp-today stub reports format error', () {
      expect(const SpTodayGoldParser().parse({}), isA<GoldFormatError>());
    });
  });

  group('monthCompare', () {
    test('November 2026 seed', () {
      final sales = [
        for (final (d, s) in [
          ('2026-11-04', pdfSales[0]), ('2026-11-04', pdfSales[1]), //
          ('2026-11-05', pdfSales[2]), ('2026-11-05', pdfSales[3]), ('2026-10-30', pdfSales[0]),
        ])
          MonthSale(date: d, weight: s.weight, received: s.received),
      ];
      const purchases = [
        PurchaseInput(date: '2026-11-02', price: 109.8, weight: 10, total: 109.8 * 10),
        PurchaseInput(date: '2026-11-03', price: 125.5, weight: 3, total: 125.5 * 3),
        PurchaseInput(date: '2026-11-04', price: 110.2, weight: 6.5), // no total → price×weight
      ];
      final c = monthCompare(sales, purchases, '2026-11');
      expect(c.salesCount, 4);
      expect(c.purchCount, 3);
      expect(f4(c.soldW), '18.9200');
      expect(f2(c.received), '2370.00');
      expect(f4(c.boughtW), '19.5000');
      expect(f2(c.boughtV), '2190.80');
      expect(f4(c.avg!), '112.3487');
      expect(sg(c.extra), '+0.5800');
      expect(monthCompare(sales, purchases, '2026-12').avg, isNull);
    });
  });

  group('Telegram parser', () {
    const fx =
        'نشرة أسعار صرف العملات مقابل الليرة السورية\nالدولار الأمريكي: شراء 154.25 | مبيع 154.75\nاليورو: شراء 168.10 | مبيع 168.90';
    const gold = 'نشرة أسعار الذهب في سوريا\nعيار 21: شراء 16,000 | مبيع 16,300';
    const xau = 'تحديث أسعار الذهب | XAU/USD\nعيار 21: 102.80\$';
    const fuel = 'نشرة أسعار المحروقات\nبنزين: 12,500';
    FxOk ok(double b, double s) => FxOk(FxRate(buy: b, sell: s));
    String ar(String t) =>
        t.replaceAllMapped(RegExp('[0-9]'), (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)]);

    test('1 newest-first, skip other posts',
        () => expect(pickFx([fuel, gold, xau, fx]), ok(154.25, 154.75)));
    test('2 first currency post wins',
        () => expect(pickFx([fx.replaceFirst('154.75', '160.00'), fx]), ok(154.25, 160)));
    test('3 arabic digits', () => expect(parseFxPost(ar(fx)), ok(154.25, 154.75)));
    test(
        '4 thousands separators',
        () => expect(
              parseFxPost(
                  'نشرة أسعار صرف العملات مقابل الليرة السورية\nالدولار الأمريكي: شراء 15,425 | مبيع 15,475'),
              ok(15425, 15475),
            ));
    test('5 gold post ignored', () => expect(parseFxPost(gold), isNull));
    test(
        '6 changed format',
        () => expect(
              pickFx([fuel, 'نشرة أسعار صرف العملات مقابل الليرة السورية\nالدولار: 154 / 155']),
              const FxFormatError(),
            ));
    test('7 no currency post', () => expect(pickFx([fuel, gold]), const FxMissing()));
  });
}
