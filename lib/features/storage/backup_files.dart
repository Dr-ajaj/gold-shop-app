/// Writes a [BackupData] as Excel, Word and PDF, and packs the three in one
/// ZIP (one tap downloads everything — REFERENCE §21).
library;

import 'package:gold_core/gold_core.dart' show tr;
import 'dart:convert';
import 'dart:typed_data';

// `archive` is excel's own dependency (see xlsx_report.dart).
// ignore: depend_on_referenced_packages
import 'package:archive/archive.dart';
import 'package:excel/excel.dart' as xl;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../export/export_assets.dart';
import '../export/xlsx_report.dart' show forceRtlXlsx;
import 'backup_data.dart';

String backupStamp(DateTime t) {
  String p(int x) => x.toString().padLeft(2, '0');
  return '${t.year}-${p(t.month)}-${p(t.day)}_${p(t.hour)}${p(t.minute)}';
}

String _when(DateTime t) => backupStamp(t).replaceFirst('_', ' ').replaceRange(13, 13, ':');

// ---------------- Excel: one RTL sheet per table ----------------

Uint8List buildBackupXlsx(BackupData d) {
  final book = xl.Excel.createExcel();
  final blank = book.getDefaultSheet() ?? 'Sheet1';
  final head = xl.CellStyle(
    bold: true,
    backgroundColorHex: xl.ExcelColor.fromHexString('#EAE2D7'),
    horizontalAlign: xl.HorizontalAlign.Center,
  );
  final title = xl.CellStyle(bold: true, fontSize: 14);
  for (final t in d.tables) {
    final s = book[t.title];
    s.cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0))
      ..value = xl.TextCellValue('${d.shopName} — ${t.title}')
      ..cellStyle = title;
    s.cell(xl.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1)).value =
        xl.TextCellValue(tr('نسخة احتياطية: {0} · {1} سطر', [_when(d.takenAt), t.rows.length]));
    for (var c = 0; c < t.columns.length; c++) {
      s.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 3))
        ..value = xl.TextCellValue(t.columns[c])
        ..cellStyle = head;
      s.setColumnWidth(c, 18);
    }
    for (var r = 0; r < t.rows.length; r++) {
      for (var c = 0; c < t.rows[r].length; c++) {
        final v = t.rows[r][c];
        if (v.isEmpty) continue;
        final n = double.tryParse(v.replaceAll(',', ''));
        s.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 4)).value =
            n != null && RegExp(r'^-?[\d,]+(\.\d+)?$').hasMatch(v) ? xl.DoubleCellValue(n) : xl.TextCellValue(v);
      }
    }
  }
  book.setDefaultSheet(d.tables.first.title);
  book.delete(blank);
  return forceRtlXlsx(Uint8List.fromList(book.encode()!));
}

// ---------------- Word: a minimal RTL .docx (tables) ----------------

String _x(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _p(String text, {bool bold = false, int size = 22}) =>
    '<w:p><w:pPr><w:bidi/><w:jc w:val="right"/></w:pPr><w:r><w:rPr><w:rtl/>${bold ? '<w:b/><w:bCs/>' : ''}'
    '<w:sz w:val="$size"/><w:szCs w:val="$size"/></w:rPr><w:t xml:space="preserve">${_x(text)}</w:t></w:r></w:p>';

String _cell(String text, {bool head = false}) =>
    '<w:tc><w:tcPr>${head ? '<w:shd w:val="clear" w:color="auto" w:fill="EAE2D7"/>' : ''}</w:tcPr>'
    '${_p(text, bold: head, size: 18)}</w:tc>';

Uint8List buildBackupDocx(BackupData d) {
  final body = StringBuffer()
    ..write(_p(tr('{0} — نسخة احتياطية كاملة', [d.shopName]), bold: true, size: 32))
    ..write(_p(tr('التاريخ: {0} · {1} سطر', [_when(d.takenAt), d.rowCount])));
  for (final t in d.tables) {
    body
      ..write(_p(''))
      ..write(_p('${t.title} (${t.rows.length})', bold: true, size: 26));
    if (t.rows.isEmpty) {
      body.write(_p(tr('لا يوجد')));
      continue;
    }
    body.write('<w:tbl><w:tblPr><w:bidiVisual/><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>'
        '${[for (final b in ['top', 'left', 'bottom', 'right', 'insideH', 'insideV']) '<w:$b w:val="single" w:sz="4" w:color="D6CBBE"/>'].join()}'
        '</w:tblBorders></w:tblPr>');
    body.write('<w:tr>${t.columns.map((c) => _cell(c, head: true)).join()}</w:tr>');
    for (final r in t.rows) {
      body.write('<w:tr>${r.map(_cell).join()}</w:tr>');
    }
    body.write('</w:tbl>');
  }
  const ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"';
  final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document $ns><w:body>$body'
      '<w:sectPr><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/>'
      '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" w:header="0" w:footer="0" w:gutter="0"/>'
      '<w:bidi/></w:sectPr></w:body></w:document>';
  const types = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';
  const rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
  final a = Archive();
  void add(String name, String text) {
    final b = utf8.encode(text);
    a.addFile(ArchiveFile(name, b.length, b));
  }

  add('[Content_Types].xml', types);
  add('_rels/.rels', rels);
  add('word/document.xml', document);
  return Uint8List.fromList(ZipEncoder().encode(a)!);
}

// ---------------- PDF: A4 landscape tables ----------------

Future<Uint8List> buildBackupPdf(BackupData d, ExportAssets assets) async {
  final base = pw.Font.ttf(assets.regular), bold = pw.Font.ttf(assets.bold);
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: base, bold: bold));
  const line = PdfColor.fromInt(0xFFD6CBBE), soft = PdfColor.fromInt(0xFFEAE2D7);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    textDirection: pw.TextDirection.rtl,
    margin: const pw.EdgeInsets.all(24),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.center,
      child: pw.Text(tr('{0} · صفحة {1} من {2}', [d.shopName, ctx.pageNumber, ctx.pagesCount]), style: const pw.TextStyle(fontSize: 8)),
    ),
    build: (ctx) => [
      pw.Text(tr('{0} — نسخة احتياطية كاملة', [d.shopName]), style: pw.TextStyle(font: bold, fontSize: 18)),
      pw.Text(tr('التاريخ: {0} · {1} سطر', [_when(d.takenAt), d.rowCount]), style: const pw.TextStyle(fontSize: 10)),
      for (final t in d.tables) ...[
        pw.SizedBox(height: 14),
        pw.Text('${t.title} (${t.rows.length})', style: pw.TextStyle(font: bold, fontSize: 13)),
        pw.SizedBox(height: 4),
        if (t.rows.isEmpty)
          pw.Text(tr('لا يوجد'), style: const pw.TextStyle(fontSize: 9))
        else
          // Right-to-left: the first column sits on the right.
          pw.TableHelper.fromTextArray(
            headers: t.columns.reversed.toList(),
            data: [for (final r in t.rows) r.reversed.toList()],
            border: pw.TableBorder.all(color: line, width: .5),
            headerDecoration: const pw.BoxDecoration(color: soft),
            headerStyle: pw.TextStyle(font: bold, fontSize: 8),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignment: pw.Alignment.centerRight,
            headerAlignment: pw.Alignment.center,
          ),
      ],
    ],
  ));
  return doc.save();
}

// ---------------- one ZIP with the three ----------------

class BackupZip {
  const BackupZip(this.bytes, this.filename);
  final Uint8List bytes;
  final String filename;
}

/// The file inside the ZIP that a restore reads.
const restoreFileExt = '.gsbackup';

/// [restore] = the encrypted copy (see device_backup.dart), next to the three
/// readable ones.
Future<BackupZip> buildBackupZip(BackupData d, {required String stem, required ExportAssets assets, String? restore}) async {
  final name = '${stem}_backup_${backupStamp(d.takenAt)}';
  final files = {
    '$name.pdf': await buildBackupPdf(d, assets),
    '$name.xlsx': buildBackupXlsx(d),
    '$name.docx': buildBackupDocx(d),
    if (restore != null) '$name$restoreFileExt': utf8.encode(restore),
  };
  final a = Archive();
  for (final e in files.entries) {
    a.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return BackupZip(Uint8List.fromList(ZipEncoder().encode(a)!), '$name.zip');
}

/// The encrypted copy inside a chosen file: the ZIP above, or the copy alone.
/// Null = nothing in it can be restored.
String? restoreFileIn(Uint8List bytes) {
  try {
    if (bytes.length > 1 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      final f = ZipDecoder().decodeBytes(bytes).files.where((f) => f.name.endsWith(restoreFileExt)).firstOrNull;
      return f == null ? null : utf8.decode(f.content as List<int>);
    }
    return utf8.decode(bytes);
  } catch (_) {
    return null;
  }
}
