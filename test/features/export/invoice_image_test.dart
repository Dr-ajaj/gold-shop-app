import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/doc_image.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';

import 'seed.dart';

class _Recorder implements FileDelivery {
  Uint8List? bytes;
  String? filename, mime;
  @override
  Future<DeliveryResult> deliver({
    required Uint8List bytes,
    required String filename,
    required String mime,
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    this.bytes = bytes;
    this.filename = filename;
    this.mime = mime;
    return const DeliveryResult(message: 'ok');
  }
}

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(File(f).readAsBytesSync().buffer.asByteData()));
  }
  await l.load();
}

({int w, int h}) _pngSize(Uint8List b) {
  final d = ByteData.sublistView(b);
  return (w: d.getUint32(16), h: d.getUint32(20));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFont('IBM Plex Sans Arabic', [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ]);
    await _loadFont('Noto Naskh Arabic', ['assets/fonts/NotoNaskhArabic-Variable.ttf']);
  });

  test('invoice PNG renders non-empty, 1080 x 1680 (two-line footer + QR)', () async {
    final data = await seedData();
    final sale = data.sales.firstWhere((s) => s.id == 's2');
    final png = await renderInvoicePng(
      sale: sale,
      shop: testShop(),
      customerName: data.customerNameOf(sale),
      remainingUsd: 100,
      options: testOptions,
      bundle: _DiskBundle(),
    );
    File('/tmp/out_invoice.png').writeAsBytesSync(png);
    expect(png.length, greaterThan(20000));
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    expect(_pngSize(png), (w: 1080, h: 1680));
  });

  test('invoice with SYP + change lines and a statement render', () async {
    final data = await seedData();
    final sale = Sale.create(
      date: '2026-11-05',
      karat: 21,
      price: 110,
      weight: 4,
      rate: 154.75,
      note: 'سوار',
      payments: const [
        PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: 100),
        PaymentLine(method: PayMethod.shamcash, currency: Currency.syp, amount: 928.5),
        PaymentLine(method: PayMethod.change, currency: Currency.usd, amount: 1),
      ],
    );
    final png = await renderInvoicePng(sale: sale, shop: testShop(), options: testOptions, bundle: _DiskBundle());
    expect(_pngSize(png).w, 1080);
    File('/tmp/out_invoice2.png').writeAsBytesSync(png);

    final st = await renderStatementPng(
      shop: testShop(),
      customerName: 'أم سامر',
      today: '2026-11-05',
      sales: data.sales.where((s) => s.customerId == 'c2').toList(),
      openDebts: [Debt(sale: data.sales.firstWhere((s) => s.id == 's2'), paidUsd: 0)],
      bundle: _DiskBundle(),
    );
    expect(st.length, greaterThan(10000));
    File('/tmp/out_statement.png').writeAsBytesSync(st);
  });

  test('shareInvoiceImage hands a PNG to the delivery', () async {
    final data = await seedData();
    final rec = _Recorder();
    await shareInvoiceImage(sale: data.sales.firstWhere((s) => s.id == 's1'), shop: testShop(), options: testOptions, delivery: rec, bundle: _DiskBundle());
    expect(rec.mime, 'image/png');
    expect(rec.filename, startsWith('dardahab_invoice_2026-11-04'));
    expect(rec.bytes!.length, greaterThan(20000));
  });

  test('basket invoice: one image for several pieces', () async {
    final data = await seedData();
    final sales = data.sales.take(3).toList();
    final png = await renderBasketInvoicePng(sales: sales, shop: testShop(), customerName: 'أبو خالد', options: testOptions, bundle: _DiskBundle());
    File('/tmp/out_basket_invoice.png').writeAsBytesSync(png);
    expect(_pngSize(png).w, 1080);
  });

  test('Saudi base: two new invoice looks, formal bilingual thanks; Dar Dahab unchanged', () async {
    final shop = aljoudShop();
    expect(invoiceStyleOf(testShop()), DocStyle.current);
    expect(invoiceStyleOf(shop), saudiBaseInvoiceStyle);
    expect(invoiceThanks(testShop()), 'شكراً لثقتكم بـ دار دهب\nThanks For Your Trust In ${testShop().nameEn}');
    final thanks = invoiceThanks(shop).split('\n');
    expect(thanks, hasLength(2));
    expect(thanks.last, startsWith('Thank you'));
    final sale = longNotesSale(extraLines: true);
    expect(buildInvoiceSpec(sale: sale, shop: shop).footer, invoiceThanks(shop));
    for (final style in DocStyle.values) {
      final png = await renderInvoicePng(sale: sale, shop: shop, customerName: 'أبو خالد', customerPhone: '0944 123 456', remainingUsd: 50, options: testOptions, bundle: _DiskBundle(), style: style);
      expect(_pngSize(png).w, 1080);
      expect(_pngSize(png).h, greaterThanOrEqualTo(1380));
      final basket = await renderBasketInvoicePng(sales: [sale, longNotesSale()], shop: shop, options: testOptions, bundle: _DiskBundle(), style: style);
      expect(_pngSize(basket).w, 1080);
    }
  });
}

/// Reads assets straight from the repository folder.
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => File(key).readAsBytesSync().buffer.asByteData();
}
