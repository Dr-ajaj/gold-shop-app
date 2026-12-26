/// Labels of the pieces: the sizes, what a code holds, and the print file.
library;

import 'dart:typed_data';

import 'package:gold_shop_app/data/contracts.dart';
import 'package:gold_shop_app/features/export/export_assets.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// What the piece's code holds: its own tag's code when it has one, else the
/// shop's number. Both are found by «قراءة الباركود» (`findByCode`).
String labelCode(ShopPiece p) => p.barcode ?? '${p.number}';

enum LabelSize {
  /// Fold-over jewellery tag: two printed halves and a thin tail.
  tail(72, 11),
  roll(50, 25),

  /// A4 paper with 3 × 9 labels.
  a4(63, 29);

  const LabelSize(this.width, this.height);

  /// Millimetres.
  final double width, height;
  String get labelAr => switch (this) {
    tail => tr('ذيل المجوهرات'),
    roll => tr('لفة 50×25'),
    a4 => tr('ورقة A4'),
  };
}

/// One page per label on a roll; whole sheets on A4.
Future<Uint8List> labelsPdf(List<ShopPiece> pieces, LabelSize size, {required String shopName, required bool qr, required ExportAssets assets}) {
  const mm = PdfPageFormat.mm;
  final regular = pw.Font.ttf(assets.regular), bold = pw.Font.ttf(assets.bold);
  final doc = pw.Document(theme: pw.ThemeData.withFont(base: regular, bold: bold));
  pw.Widget t(String s, double pt, {bool b = false}) =>
      pw.Text(s, maxLines: 1, textDirection: pw.TextDirection.rtl, style: pw.TextStyle(fontSize: pt, fontWeight: b ? pw.FontWeight.bold : null));
  pw.Widget code(ShopPiece p, double side) => pw.SizedBox(
    width: qr ? side : side * 1.5,
    height: side,
    child: pw.BarcodeWidget(barcode: qr ? pw.Barcode.qrCode(errorCorrectLevel: pw.BarcodeQRCorrectionLevel.medium) : pw.Barcode.code128(), data: labelCode(p), drawText: false),
  );
  // Two texts: one line of both loses a space in the print.
  pw.Widget facts(ShopPiece p, double pt, {bool b = false}) => pw.Row(
    mainAxisSize: pw.MainAxisSize.min,
    children: [t(tr('{0} جم', [f2(p.weight)]), pt, b: b), pw.SizedBox(width: pt), t(tr('عيار {0}', [p.karat]).replaceFirst(' ', '\u00a0\u00a0'), pt, b: b)],
  );
  pw.Widget label(ShopPiece p) => size == LabelSize.tail
      ? pw.Row(
          children: [
            // The tail carries nothing.
            pw.SizedBox(width: 28 * mm),
            pw.SizedBox(width: 22 * mm, child: pw.Center(child: code(p, 9 * mm))),
            pw.SizedBox(
              width: 22 * mm,
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 1.2 * mm),
                child: pw.Column(mainAxisAlignment: pw.MainAxisAlignment.center, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [facts(p, 5.5, b: true), t(p.name, 5), t('${p.number}', 5)]),
              ),
            ),
          ],
        )
      : pw.Padding(
          padding: const pw.EdgeInsets.all(2 * mm),
          child: pw.Row(
            children: [
              code(p, (qr ? 19 : 12) * mm),
              pw.SizedBox(width: 2 * mm),
              pw.Expanded(
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.center,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [t(shopName, 6.5), pw.SizedBox(height: 1 * mm), t(p.name, 8.5, b: true), facts(p, 7.5), t(tr('رقم {0}', [p.number]), 6.5)],
                ),
              ),
            ],
          ),
        );
  if (size == LabelSize.a4) {
    const perPage = 27;
    for (var i = 0; i < pieces.length; i += perPage) {
      final page = pieces.sublist(i, i + perPage > pieces.length ? pieces.length : i + perPage);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(horizontal: 10 * mm, vertical: 17 * mm),
          build: (_) => pw.Column(
            children: [
              for (var r = 0; r < page.length; r += 3)
                pw.Row(
                  children: [
                    // Read from the right: the first label is at the right edge.
                    for (final i in [r + 2, r + 1, r]) pw.SizedBox(width: size.width * mm, height: size.height * mm, child: i < page.length ? label(page[i]) : null),
                  ],
                ),
            ],
          ),
        ),
      );
    }
  } else {
    for (final p in pieces) {
      doc.addPage(pw.Page(pageFormat: PdfPageFormat(size.width * mm, size.height * mm), margin: pw.EdgeInsets.zero, build: (_) => label(p)));
    }
  }
  return doc.save();
}
