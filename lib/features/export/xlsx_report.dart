/// Excel export: three RTL sheets (السجل / المشتريات / المقارنة الشهرية).
///
/// Same layout and number formats as the owner's page; the ledger sheet has
/// the owner's 16 columns followed by 9 payment columns.
library;

import 'dart:convert';
import 'dart:typed_data';

// `archive` is excel's own dependency; used to patch the sheet views below.
// ignore: depend_on_referenced_packages
import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xl;

import 'export_models.dart';
import 'export_rows.dart';
import 'stock_period.dart';

const sheetLedger = 'السجل';
const sheetPurchases = 'المشتريات';
const sheetCompare = 'المقارنة الشهرية';
const sheetStock = 'الجرد';
const sheetMovements = 'حركة المخزون';
const sheetClients = 'العملاء';

xl.CellValue? _cell(Object? v) => switch (v) {
      null => null,
      String s when s.isEmpty => null,
      String s => xl.TextCellValue(s),
      int i => xl.IntCellValue(i),
      num n => xl.DoubleCellValue(n.toDouble()),
      _ => xl.TextCellValue(v.toString()),
    };

xl.NumFormat _fmt(String code) => xl.NumFormat.custom(formatCode: code);

final _head = xl.CellStyle(
  bold: true,
  backgroundColorHex: xl.ExcelColor.fromHexString('#EAE2D7'),
  fontColorHex: xl.ExcelColor.fromHexString('#2B1F1A'),
  horizontalAlign: xl.HorizontalAlign.Center,
  textWrapping: xl.TextWrapping.WrapText,
);
final _title = xl.CellStyle(bold: true, fontSize: 14, fontColorHex: xl.ExcelColor.fromHexString('#4A332C'));

/// Writes title, range, blank, header, data rows and the total row to [sheet]
/// and applies [formats] (column → number format) to numeric cells.
void _fill(
  xl.Sheet sheet, {
  required String title,
  required String range,
  required List<String> head,
  required List<List<Object>> rows,
  required List<Object> tot,
  required Map<int, xl.NumFormat> formats,
  required List<double> widths,
}) {
  sheet.isRTL = true;
  void put(int r, int c, Object? v, [xl.CellStyle? style]) {
    final value = _cell(v);
    if (value == null) return;
    sheet.updateCell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r), value, cellStyle: style);
  }

  put(0, 0, title, _title);
  put(1, 0, range);
  for (var c = 0; c < head.length; c++) {
    put(3, c, head[c], _head);
  }
  final last = 4 + rows.length;
  final all = [...rows, tot];
  for (var i = 0; i < all.length; i++) {
    final r = 4 + i, isTot = r == last;
    for (var c = 0; c < all[i].length; c++) {
      final v = all[i][c];
      final isNum = v is num;
      final f = isNum ? formats[c] : null;
      put(
        r,
        c,
        v,
        (f != null || isTot)
            ? xl.CellStyle(
                bold: isTot,
                backgroundColorHex: isTot ? xl.ExcelColor.fromHexString('#EAE2D7') : xl.ExcelColor.none,
                numberFormat: f ?? xl.NumFormat.standard_0,
              )
            : null,
      );
    }
  }
  for (var c = 0; c < widths.length; c++) {
    sheet.setColumnWidth(c, widths[c]);
  }
}

/// Builds the workbook bytes for [from]..[to] (ISO dates).
Uint8List buildLedgerXlsx({
  required ExportData data,
  required String from,
  required String to,
  required String shopName,
  ExportOptions options = const ExportOptions(),
  StockPeriod? stock,
}) {
  final book = xl.Excel.createExcel();
  final blank = book.getDefaultSheet() ?? 'Sheet1';

  final d2 = _fmt('0.00'), d4 = _fmt('0.0000'), money = _fmt('#,##0.00');

  final ledger = buildLedger(data, from, to, options);
  _fill(
    book[sheetLedger],
    title: shopName,
    range: 'من $from إلى $to',
    head: [...localHead(ledgerHead), ...localPaymentHead],
    rows: [for (final r in ledger.rows) r.cells],
    tot: ledger.tot,
    formats: {
      12: d4, 14: d4, 15: d4, // the owner's 0.0000 columns
      for (var c = 17; c <= 23; c++) c: money,
      24: _fmt('#,##0.##'),
    },
    widths: [
      for (var i = 0; i < ledgerHead.length + paymentHead.length; i++)
        i == 6 ? 36 : i == 2 ? 18 : i == 16 ? 44 : 13,
    ],
  );

  final pu = buildPurchases(data, from, to);
  _fill(
    book[sheetPurchases],
    title: '$shopName — المشتريات',
    range: 'من $from إلى $to',
    head: localHead(purchaseHead),
    rows: pu.rows,
    tot: pu.tot,
    formats: {2: d2, 4: d2, 3: d4},
    widths: [for (var i = 0; i < purchaseHead.length; i++) i == 0 ? 30 : 15],
  );

  final cm = buildComparison(data, from, to);
  _fill(
    book[sheetCompare],
    title: '$shopName — المقارنة الشهرية',
    range: 'ضمن الفترة من $from إلى $to',
    head: localHead(compareHead),
    rows: cm.rows,
    tot: cm.tot,
    formats: {2: d2, 4: d2, 5: d2, 1: d4, 3: d4, 6: d4, 7: d4},
    widths: [for (var i = 0; i < compareHead.length; i++) i == 0 ? 12 : 22],
  );

  if (stock != null) _stockSheets(book, stock, '$shopName — ${stock.branch}', 'من $from إلى $to');

  book.setDefaultSheet(sheetLedger);
  book.delete(blank);
  return _forceRtl(Uint8List.fromList(book.encode()!));
}

/// «الجرد»، «حركة المخزون» و«العملاء».
void _stockSheets(xl.Excel book, StockPeriod stock, String title, String range) {
  void table(String name, List<String> head, List<List<Object>> rows, List<double> widths) {
    final sheet = book[name]..isRTL = true;
    void put(int r, int c, Object v, [xl.CellStyle? style]) {
      final value = _cell(v);
      if (value != null) sheet.updateCell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r), value, cellStyle: style);
    }

    put(0, 0, title, _title);
    put(1, 0, range);
    for (var c = 0; c < head.length; c++) {
      put(3, c, head[c], _head);
      sheet.setColumnWidth(c, widths[c]);
    }
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < rows[r].length; c++) {
        put(4 + r, c, rows[r][c]);
      }
    }
  }

  table(sheetStock, ['العيار', 'أول المدة (جم)', 'الداخل (جم)', 'الخارج (جم)', 'آخر المدة (جم)'], [
    for (final r in stock.rows) [r.karat, r.opening, r.added, r.removed, r.closing],
  ], [10, 18, 16, 16, 18]);
  table(sheetMovements, ['التاريخ', 'العملية', 'العيار', 'الوزن (جم)', 'بواسطة'], [
    for (final m in stock.movements) [m.date, m.title, m.karat, m.grams, m.by],
  ], [14, 26, 10, 14, 20]);
  table(sheetClients, ['العميل', 'الهاتف', 'التاريخ', 'العيار', 'الوزن (جم)', 'القطعة'], [
    for (final c in stock.clients)
      for (final s in c.sales) [c.name, c.phone, s.date, s.karat, s.weight, s.note],
  ], [24, 18, 14, 10, 14, 30]);
}

/// excel 4.0.6 only writes `rightToLeft` for the template's own sheet, not for
/// sheets added later — so every worksheet view is patched here.
Uint8List _forceRtl(Uint8List xlsx) {
  final zip = ZipDecoder().decodeBytes(xlsx);
  final out = Archive();
  for (final f in zip.files) {
    if (f.isFile && f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml')) {
      var xml = utf8.decode(f.content as List<int>);
      if (!xml.contains('rightToLeft=')) {
        xml = xml.replaceFirst('<sheetView workbookViewId="0"', '<sheetView rightToLeft="1" workbookViewId="0"');
      }
      final bytes = utf8.encode(xml);
      out.addFile(ArchiveFile(f.name, bytes.length, bytes));
    } else if (f.isFile) {
      out.addFile(ArchiveFile(f.name, f.size, f.content));
    }
  }
  return Uint8List.fromList(ZipEncoder().encode(out)!);
}

/// Right-to-left views on every sheet (used by the full backup too).
Uint8List forceRtlXlsx(Uint8List xlsx) => _forceRtl(xlsx);
