import 'dart:io';

import 'package:excel/excel.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/export_models.dart';
import 'package:gold_shop_app/features/export/pdf_report.dart';
import 'package:gold_shop_app/features/export/xlsx_report.dart';

import 'seed.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PDF: totals text contains 2.2517 for the seed', () async {
    final data = await seedData();
    final pdf = await buildSalesPdf(
      data: data,
      from: '2026-11-01',
      to: '2026-11-05',
      shop: testShop(),
      assets: testAssets(),
      options: testOptions,
    );
    expect(pdf.bytes.sublist(0, 5), '%PDF-'.codeUnits);
    expect(pdf.texts, contains('2.2517'));
    expect(pdf.texts, contains('2370.00'));
    expect(pdf.texts, contains('18.92'));
    expect(pdf.texts, contains('250.69'));
    expect(pdf.texts, contains('2119.31'));
    expect(pdf.texts.where((t) => t.startsWith('دار دهب  ·  صفحة')), isNotEmpty);
    File('/tmp/out_sales.pdf').writeAsBytesSync(pdf.bytes);
  });

  test('Excel: 3 RTL sheets, net total 2.2517', () async {
    final data = await seedData();
    final bytes = buildLedgerXlsx(
      data: data,
      from: '2026-11-01',
      to: '2026-11-05',
      shopName: 'دار دهب',
      options: testOptions,
    );
    File('/tmp/out_sales.xlsx').writeAsBytesSync(bytes);
    final book = xl.Excel.decodeBytes(bytes);
    expect(book.tables.keys.toList(), [sheetLedger, sheetPurchases, sheetCompare]);
    expect(book.tables.values.every((s) => s.isRTL), isTrue);
    final ledger = book[sheetLedger];
    // title, range, blank, header, 4 sales, total
    expect(ledger.maxRows, 9);
    expect(ledger.maxColumns, 25); // 16 owner's + 9 payment columns
    final total = ledger.row(8);
    expect(f4(double.parse('${total[12]!.value}')), '2.2517');
    expect(f2(double.parse('${total[7]!.value}')), '2370.00');
  });

  test('PDF (Saudi base): the small lines of a sale get rows of their own', () async {
    final data = await seedData();
    final pdf = await buildSalesPdf(
      data: ExportData(sales: [...data.sales, longNotesSale(), longNotesSale(extraLines: true)]),
      from: '2026-11-01',
      to: '2026-12-30',
      shop: aljoudShop(),
      assets: testAssets(),
      options: testOptions,
    );
    expect(pdf.bytes.sublist(0, 5), '%PDF-'.codeUnits);
    expect(pdf.texts, contains('القراءة: خمسة عشر غراماً وتسعة وعشرون سانتي'));
    expect(pdf.texts.where((t) => t.startsWith('أجرة الورشة 0.085')), hasLength(2));
    // The long payment wraps onto more lines instead of being cut short.
    final pays = pdf.texts.where((t) => t.startsWith('الدفع: ')).toList();
    expect(pays, hasLength(6));
    expect(pays.any((t) => t.endsWith('…')), isFalse);
    expect(pdf.texts.where((t) => !t.startsWith('الدفع: ') && t.contains('الباقي للزبون')), hasLength(1));
    File('/tmp/out_sales_aljoud.pdf').writeAsBytesSync(pdf.bytes);
  });
}
