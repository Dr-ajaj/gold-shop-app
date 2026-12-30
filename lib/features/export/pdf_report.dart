/// PDF export of the sales ledger — A4, drawn page by page in the layout of
/// the approved reference (logo, title, range, summary band, numbered sale
/// cards, totals card, footer "shop · صفحة N").
///
/// Text is real PDF text (selectable / searchable): Arabic is shaped and
/// re-ordered with the `pdf` package's bidi pass and drawn with the bundled
/// IBM Plex Sans Arabic fonts.
library;

import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'dart:io' show zlib;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:gold_core/gold_core.dart' show tx;
import 'package:pdf/pdf.dart';
// The shaping/bidi pass of the pdf package is not exported publicly.
// ignore: implementation_imports
import 'package:pdf/src/pdf/font/bidi_utils.dart' as bidi;

import '../../core/config/shop_config.dart';
import '../../data/data.dart' show f2, f4;
import 'export_assets.dart';
import 'export_models.dart';
import 'export_rows.dart';
import 'stock_period.dart';

/// Result of [buildSalesPdf].
class SalesPdf {
  const SalesPdf({required this.bytes, required this.pageCount, required this.texts});
  final Uint8List bytes;
  final int pageCount;

  /// Every string drawn, in logical order (handy for tests).
  final List<String> texts;
}

// Design space of the original export: 1240 x 1754 "px" mapped onto A4.
const double _pw = 1240, _ph = 1754;
const double _l = 60, _r = _pw - 60, _iw = _r - _l;
const double _cardH = 304; // 280 of the reference + one small payment line

final _colors = (
  bg: PdfColor.fromInt(0xFFF7F3ED),
  card: PdfColor.fromInt(0xFFFCFAF7),
  line: PdfColor.fromInt(0xFFD6CBBE),
  soft: PdfColor.fromInt(0xFFEAE2D7),
  dark: PdfColor.fromInt(0xFF2B1F1A),
  label: PdfColor.fromInt(0xFF6F5E54),
  value: PdfColor.fromInt(0xFF4A332C),
  neg: PdfColor.fromInt(0xFFA32D2D),
);

enum _Align { left, center, right }

enum _W { regular, medium, bold }

class _Pen {
  _Pen(this.doc, this.fonts, this.naskh, this.texts);
  final PdfDocument doc;
  final Map<_W, PdfFont> fonts;
  final PdfFont naskh;
  final List<String> texts;
  late PdfGraphics g;

  static final double k = PdfPageFormat.a4.width / _pw;
  double _x(double x) => x * k;
  double _y(double y) => (_ph - y) * k;

  void newPage() {
    final page = PdfPage(doc, pageFormat: PdfPageFormat.a4);
    g = page.getGraphics();
    rrect(0, 0, _pw, _ph, 0, fill: _colors.bg);
  }

  void rrect(double x, double y, double w, double h, double r, {PdfColor? fill, PdfColor? stroke, double lw = 1.5}) {
    if (r <= 0) {
      g.drawRect(_x(x), _y(y + h), w * k, h * k);
    } else {
      g.drawRRect(_x(x), _y(y + h), w * k, h * k, r * k, r * k);
    }
    if (fill != null) {
      g.setFillColor(fill);
      g.fillPath();
    } else if (stroke != null) {
      g.setStrokeColor(stroke);
      g.setLineWidth(lw * k);
      g.strokePath();
    }
  }

  void line(double x1, double y1, double x2, double y2, PdfColor c, double lw) {
    g.setStrokeColor(c);
    g.setLineWidth(lw * k);
    g.moveTo(_x(x1), _y(y1));
    g.lineTo(_x(x2), _y(y2));
    g.strokePath();
  }

  /// Logical text → visual run ready for left-to-right glyph drawing.
  static String visual(String s) => bidi.logicalToVisual(s).split(' ').reversed.join(' ');

  double width(String s, double size, {_W w = _W.regular, PdfFont? font}) =>
      (font ?? fonts[w]!).stringMetrics(visual(s)).width * size;

  /// `fit()` of the original: truncate with an ellipsis to [maxW] px.
  String fit(String t, double size, _W w, double maxW) {
    if (width(t, size, w: w) <= maxW) return t;
    var s = t;
    while (s.length > 1 && width('$s…', size, w: w) > maxW) {
      s = s.substring(0, s.length - 1);
    }
    return '$s…';
  }

  void text(
    String t,
    double x,
    double baseline,
    double size,
    PdfColor color, {
    _Align align = _Align.right,
    _W weight = _W.regular,
    PdfFont? font,
  }) {
    texts.add(t);
    final v = visual(t);
    final f = font ?? fonts[weight]!;
    final w = f.stringMetrics(v).width * size;
    final left = switch (align) {
      _Align.left => x,
      _Align.center => x - w / 2,
      _Align.right => x - w,
    };
    g.setFillColor(color);
    g.drawString(f, size * k, v, _x(left), _y(baseline));
  }

  /// Grid of stats as `statGrid` of the original: first cell on the right.
  ///
  /// [fit] (Saudi base): a label or value wider than its cell is drawn
  /// smaller instead of running into the next cell.
  void statGrid(List<_Stat> cells, int cols, double cellH, double top, {bool fit = false}) {
    final cw = _iw / cols;
    for (var i = 0; i < cells.length; i++) {
      final c = cells[i];
      final col = i % cols, row = i ~/ cols;
      final cx = _r - col * cw - cw / 2;
      final cy = top + row * cellH;
      if (c.highlight) rrect(_r - (col + 1) * cw + 8, cy + 4, cw - 16, cellH - 8, 12, fill: _colors.soft);
      final ls = fit ? fitSize(c.label, 21, _W.regular, cw - 28) : 21.0;
      final vs = fit ? fitSize(c.value, 34, _W.bold, cw - 28) : 34.0;
      text(c.label, cx, cy + cellH * .38, ls, _colors.label, align: _Align.center);
      text(c.value, cx, cy + cellH * .8, vs, c.negative ? _colors.neg : _colors.value, align: _Align.center, weight: _W.bold);
    }
  }

  /// [size], or the size at which [t] is [maxW] px wide when it is wider.
  double fitSize(String t, double size, _W w, double maxW) {
    final tw = width(t, size, w: w);
    return tw <= maxW ? size : size * maxW / tw;
  }

  /// [t] broken on spaces into lines no wider than [maxW] px.
  List<String> wrap(String t, double size, _W w, double maxW) {
    final out = <String>[];
    var cur = '';
    for (final word in t.split(' ')) {
      final next = cur.isEmpty ? word : '$cur $word';
      if (cur.isNotEmpty && width(next, size, w: w) > maxW) {
        out.add(cur);
        cur = word;
      } else {
        cur = next;
      }
    }
    if (cur.isNotEmpty) out.add(cur);
    return [for (final l in out) width(l, size, w: w) > maxW ? fit(l, size, w, maxW) : l];
  }
}

class _Stat {
  const _Stat(this.label, this.value, {this.highlight = false, this.negative = false});
  final String label, value;
  final bool highlight, negative;
}

/// JS-style number text: `0.5` → "0.5", `2.0` → "2".
String _num(double v) {
  final s = v.toString();
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

Future<({Uint8List rgba, int w, int h})?> _decode(Uint8List png) async {
  try {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final r = (rgba: bd!.buffer.asUint8List(), w: frame.image.width, h: frame.image.height);
    frame.image.dispose();
    codec.dispose();
    return r;
  } catch (_) {
    return null;
  }
}

/// Builds the sales PDF for [from]..[to] (ISO dates).
Future<SalesPdf> buildSalesPdf({
  required ExportData data,
  required String from,
  required String to,
  required ShopConfig shop,
  required ExportAssets assets,
  ExportOptions options = const ExportOptions(),
  StockPeriod? stock,
}) async {
  final ledger = buildLedger(data, from, to, options);
  final doc = PdfDocument(deflate: kIsWeb ? null : zlib.encode);
  PdfInfo(doc, title: '${shop.nameAr} — سجل المبيعات $from → $to', author: shop.nameAr, creator: shop.nameAr);
  final texts = <String>[];
  final pen = _Pen(
    doc,
    {
      _W.regular: PdfTtfFont(doc, assets.regular),
      _W.medium: PdfTtfFont(doc, assets.medium),
      _W.bold: PdfTtfFont(doc, assets.bold),
    },
    PdfTtfFont(doc, assets.naskh),
    texts,
  );

  PdfImage? logo;
  if (assets.logo != null) {
    final d = await _decode(assets.logo!);
    if (d != null) logo = PdfImage(doc, image: d.rgba, width: d.w, height: d.h);
  }

  final range = 'من $from إلى $to';
  var pageNo = 0;
  var y = 0.0;

  void finishPage() {
    pen.line(_l, _ph - 70, _r, _ph - 70, _colors.line, 1);
    pen.text('${shop.nameAr}  ·  صفحة $pageNo', _pw / 2, _ph - 36, 20, _colors.label, align: _Align.center);
  }

  void startPage() {
    pageNo++;
    pen.newPage();
    if (pageNo == 1) {
      var hy = 60.0;
      if (logo != null) {
        final h = 110.0, w = (h * logo.width / logo.height).clamp(0, 500).toDouble();
        pen.g.drawImage(logo, pen._x((_pw - w) / 2), pen._y(hy + h), w * _Pen.k, h * _Pen.k);
        hy += h + 20;
      } else {
        texts.add(shop.nameAr);
        pen.g.setFillColor(_colors.value);
        final v = _Pen.visual(shop.nameAr);
        final tw = pen.naskh.stringMetrics(v).width * 72;
        pen.g.drawString(pen.naskh, 72 * _Pen.k, v, pen._x((_pw - tw) / 2), pen._y(hy + 70));
        hy += 100;
      }
      pen.text('سجل المبيعات', _pw / 2, hy + 30, 30, _colors.dark, align: _Align.center, weight: _W.bold);
      pen.text(range, _pw / 2, hy + 72, 24, _colors.label, align: _Align.center);
      y = hy + 110;
    } else {
      pen.text('${shop.nameAr} — سجل المبيعات', _r, 80, 28, _colors.value, weight: _W.bold);
      pen.text(range, _l, 80, 22, _colors.label, align: _Align.left);
      pen.line(_l, 100, _r, 100, _colors.line, 1.5);
      y = 130;
    }
  }

  startPage();

  // Summary band.
  const sumH = 2 * 100 + 40.0;
  pen.rrect(_l, y, _iw, sumH, 18, fill: _colors.card);
  pen.rrect(_l, y, _iw, sumH, 18, stroke: _colors.line);
  pen.statGrid([
    _Stat('عدد العمليات', '${ledger.count}'),
    _Stat(tx('الوزن الإجمالي (غ)', 'الوزن الإجمالي (جم)'), f2(ledger.weight)),
    _Stat('المبلغ المستلم', LocalCur.n2(ledger.received)),
    _Stat(tx('قيمة الدهب', 'قيمة الذهب'), LocalCur.n2(ledger.base)),
    _Stat('الربح الإجمالي ${LocalCur.sym}', LocalCur.n2(ledger.profit)),
    _Stat(tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), f4(ledger.net), highlight: true, negative: ledger.net < 0),
  ], 3, 100, y + 20, fit: shop.saudiBase);
  y += sumH + 30;

  // Saudi base: the small lines of a card get rows of their own under the
  // grid (they ran into the grid's values before); Dar Dahab keeps its card.
  final roomy = shop.saudiBase;

  // Sale cards.
  for (var i = 0; i < ledger.rows.length; i++) {
    final row = ledger.rows[i];
    final s = row.sale, c = row.c;
    if (roomy) {
      // Notes, each on its own full-width row (long ones wrap).
      const noteW = _iw - 48, lineH = 32.0;
      final notes = <(String, double, _W, PdfColor)>[
        if (c.fee > 0) (tx('أجرة الورشة ${_num(c.fee)} غ/غ = ${f4(c.feeGrams)} غ', 'أجرة الورشة ${_num(c.fee)} جم/جم = ${f4(c.feeGrams)} جم'), 21, _W.medium, _colors.value),
        for (final l in pen.wrap('القراءة: ${row.reading}', 21, _W.regular, noteW)) (l, 21, _W.regular, _colors.label),
        for (final l in pen.wrap('الدفع: ${row.payText}', 21, _W.regular, noteW)) (l, 21, _W.regular, _colors.label),
      ];
      const gridTop = 66.0, gridH = 200.0, notesTop = gridTop + gridH + 14;
      final h = notesTop + 14 + notes.length * lineH + 10;
      if (y + h > _ph - 100) {
        finishPage();
        startPage();
      }
      pen.rrect(_l, y, _iw, h, 16, fill: _colors.card);
      pen.rrect(_l, y, _iw, 60, 16, fill: _colors.soft);
      pen.rrect(_l, y + 30, _iw, 30, 0, fill: _colors.soft);
      pen.rrect(_l, y, _iw, h, 16, stroke: _colors.line);
      pen.text('${i + 1}.  ${row.day}  ${s.date}', _r - 24, y + 40, 28, _colors.dark, weight: _W.bold);
      if (s.note.isNotEmpty) {
        pen.text(pen.fit(s.note, 26, _W.medium, 340), _pw / 2, y + 40, 26, _colors.value, align: _Align.center, weight: _W.medium);
      }
      pen.text('عيار ${s.karat}', _l + 24, y + 40, 28, _colors.value, align: _Align.left, weight: _W.bold);
      pen.statGrid([
        _Stat(tx('سعر الغرام', 'سعر الجرام'), LocalCur.n2(s.price)),
        _Stat(tx('الوزن (غ)', 'الوزن (جم)'), f2(row.weight2)),
        _Stat('المبلغ المستلم', LocalCur.n2(s.receivedUsd)),
        _Stat(tx('قيمة الدهب', 'قيمة الذهب'), LocalCur.n2(c.base)),
        _Stat('الربح الإجمالي ${LocalCur.sym}', LocalCur.n2(c.grossUSD)),
        _Stat(tx('سعر بيع الغرام', 'سعر بيع الجرام'), LocalCur.n4(c.sellPerGram)),
        _Stat(tx('أجور الغرام ${LocalCur.sym}', 'أجور الجرام ${LocalCur.sym}'), LocalCur.n4(c.markupPerGram)),
        _Stat(tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), f4(c.net), highlight: true, negative: c.net < 0),
      ], 4, 100, y + gridTop, fit: true);
      pen.line(_l + 24, y + notesTop, _r - 24, y + notesTop, _colors.soft, 1.5);
      for (var k = 0; k < notes.length; k++) {
        final n = notes[k];
        pen.text(n.$1, _r - 24, y + notesTop + 14 + (k + 1) * lineH - 8, n.$2, n.$4, weight: n.$3);
      }
      y += h + 18;
      continue;
    }
    if (y + _cardH > _ph - 100) {
      finishPage();
      startPage();
    }
    pen.rrect(_l, y, _iw, _cardH, 16, fill: _colors.card);
    pen.rrect(_l, y, _iw, 60, 16, fill: _colors.soft);
    pen.rrect(_l, y + 30, _iw, 30, 0, fill: _colors.soft);
    pen.rrect(_l, y, _iw, _cardH, 16, stroke: _colors.line);
    pen.text('${i + 1}.  ${row.day}  ${s.date}', _r - 24, y + 40, 28, _colors.dark, weight: _W.bold);
    if (s.note.isNotEmpty) {
      pen.text(pen.fit(s.note, 26, _W.medium, 340), _pw / 2, y + 40, 26, _colors.value, align: _Align.center, weight: _W.medium);
    }
    pen.text('عيار ${s.karat}', _l + 24, y + 40, 28, _colors.value, align: _Align.left, weight: _W.bold);
    pen.statGrid([
      _Stat(tx('سعر الغرام', 'سعر الجرام'), LocalCur.n2(s.price)),
      _Stat(tx('الوزن (غ)', 'الوزن (جم)'), f2(row.weight2)),
      _Stat('المبلغ المستلم', LocalCur.n2(s.receivedUsd)),
      _Stat(tx('قيمة الدهب', 'قيمة الذهب'), LocalCur.n2(c.base)),
      _Stat('الربح الإجمالي ${LocalCur.sym}', LocalCur.n2(c.grossUSD)),
      _Stat(tx('سعر بيع الغرام', 'سعر بيع الجرام'), LocalCur.n4(c.sellPerGram)),
      _Stat(tx('أجور الغرام ${LocalCur.sym}', 'أجور الجرام ${LocalCur.sym}'), LocalCur.n4(c.markupPerGram)),
      _Stat(tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), f4(c.net), highlight: true, negative: c.net < 0),
    ], 4, 100, y + 66);
    final feeTxt = c.fee > 0 ? tx('أجرة الورشة ${_num(c.fee)} غ/غ = ${f4(c.feeGrams)} غ', 'أجرة الورشة ${_num(c.fee)} جم/جم = ${f4(c.feeGrams)} جم') : '';
    pen.text(
      pen.fit('القراءة: ${row.reading}', 21, _W.regular, feeTxt.isNotEmpty ? _iw - 470 : _iw - 48),
      _r - 24,
      y + _cardH - 40,
      21,
      _colors.label,
    );
    if (feeTxt.isNotEmpty) {
      pen.text(feeTxt, _l + 24, y + _cardH - 40, 21, _colors.value, align: _Align.left, weight: _W.medium);
    }
    pen.text(pen.fit('الدفع: ${row.payText}', 19, _W.regular, _iw - 48), _r - 24, y + _cardH - 14, 19, _colors.label);
    y += _cardH + 18;
  }

  // Totals card.
  if (y + 190 > _ph - 100) {
    finishPage();
    startPage();
  }
  pen.rrect(_l, y, _iw, 170, 16, fill: _colors.soft);
  pen.rrect(_l, y, _iw, 170, 16, stroke: _colors.line);
  pen.text('المجموع', _r - 24, y + 40, 28, _colors.dark, weight: _W.bold);
  pen.statGrid([
    _Stat(tx('الوزن (غ)', 'الوزن (جم)'), f2(ledger.weight)),
    _Stat('المبلغ المستلم', LocalCur.n2(ledger.received)),
    _Stat(tx('قيمة الدهب', 'قيمة الذهب'), LocalCur.n2(ledger.base)),
    _Stat('الربح الإجمالي ${LocalCur.sym}', LocalCur.n2(ledger.profit)),
    _Stat(tx('صافي الربح (غرام)', 'صافي الربح (جرام)'), f4(ledger.net), negative: ledger.net < 0),
  ], 5, 100, y + 55, fit: shop.saudiBase);
  if (stock != null) {
    y += 200;
    // One table: heading, column names, then rows; a new page when full.
    void table(String title, List<String> head, List<List<String>> rows) {
      final cw = _iw / head.length;
      void line(List<String> cells, {bool header = false}) {
        if (header) pen.rrect(_l, y, _iw, 46, 8, fill: _colors.soft);
        for (var i = 0; i < cells.length; i++) {
          final w = header ? _W.bold : _W.regular;
          pen.text(pen.fit(cells[i], 21, w, cw - 12), _r - i * cw - cw / 2, y + 31, 21, _colors.value, align: _Align.center, weight: w);
        }
        y += 46;
      }

      void heading() {
        pen.text('$title — ${stock.branch}', _r, y + 30, 28, _colors.dark, weight: _W.bold);
        y += 46;
        line(head, header: true);
      }

      if (y + 140 > _ph - 100) {
        finishPage();
        startPage();
      }
      heading();
      for (final row in rows) {
        if (y + 46 > _ph - 90) {
          finishPage();
          startPage();
          heading();
        }
        line(row);
      }
      y += 34;
    }

    table('الجرد', ['العيار', 'أول المدة (جم)', 'الداخل (جم)', 'الخارج (جم)', 'آخر المدة (جم)'], [
      for (final r in stock.rows) ['${r.karat}', f2(r.opening), f2(r.added), f2(r.removed), f2(r.closing)],
    ]);
    table('حركة المخزون', ['التاريخ', 'العملية', 'العيار', 'الوزن (جم)', 'بواسطة'], [
      for (final m in stock.movements) [m.date, m.title, '${m.karat}', '${m.grams > 0 ? '+' : '-'}${f2(m.grams.abs())}', m.by],
    ]);
    table('العملاء', ['العميل', 'الهاتف', 'التاريخ', 'العيار', 'الوزن (جم)'], [
      for (final c in stock.clients)
        for (final s in c.sales) [c.name, c.phone, s.date, '${s.karat}', f2(s.weight)],
    ]);
  }
  finishPage();

  return SalesPdf(bytes: Uint8List.fromList(await doc.save()), pageCount: pageNo, texts: texts);
}
