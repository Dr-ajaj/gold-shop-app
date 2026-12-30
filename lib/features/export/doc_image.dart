/// Renders the ivory "document" PNGs (sale invoice, customer statement) —
/// a port of the prototype's `drawDoc` canvas drawing onto `dart:ui`, so the
/// Arabic text is shaped by the engine exactly like on screen.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/theme/app_theme.dart' show AppFonts;
import 'doc_image_styles.dart';

/// Look of a document image: [current] is the ivory look (Dar Dahab's, and
/// every shop's until it picks another); [classic] and [modern] are the two
/// Saudi-base looks of `doc_image_styles.dart`.
enum DocStyle { current, classic, modern }

/// One boxed block of text lines under a bold heading («القراءة», «الدفع»…).
class DocSection {
  const DocSection(this.heading, this.lines);
  final String heading;
  final List<String> lines;
}

/// Everything one document image shows.
class DocImageSpec {
  const DocImageSpec({
    required this.title,
    required this.sub,
    required this.rows,
    this.sections = const [],
    required this.totalLabel,
    required this.totalValue,
    required this.footer,
    this.minHeight = 1380,
    this.qrData,
  });

  /// Text encoded in a small QR drawn under the footer (null = no QR).
  final String? qrData;

  final String title;
  final String sub;

  /// (label on the right, value on the left).
  final List<(String, String)> rows;
  final List<DocSection> sections;
  final String totalLabel, totalValue;
  final String footer;

  /// The invoice is 1080 × 1380; longer documents grow.
  final double minHeight;
}

/// Colours of the document (same ivory palette as the PDF).
abstract final class _C {
  static const bg = Color(0xFFF7F3ED);
  static const dark = Color(0xFF2B1F1A);
  static const label = Color(0xFF6F5E54);
  static const val = Color(0xFF4A332C);
  static const line = Color(0xFFD6CBBE);
  static const soft = Color(0xFFEAE2D7);
  static const card = Color(0xFFFCFAF7);
  static const gold = Color(0xFFB38F3C);
}

const double _qrSide = 200, _qrBlock = _qrSide + 70;
const double _w = 1080, _p = 60, _iw = _w - 2 * _p;

TextPainter _tp(
  String text,
  double size,
  FontWeight weight,
  Color color, {
  double? maxWidth,
  int? maxLines,
  double? lineHeight,
  TextAlign align = TextAlign.right,
}) {
  final p = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: AppFonts.body,
        fontFamilyFallback: const [AppFonts.heading, AppFonts.numbers],
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: lineHeight == null ? null : lineHeight / size,
      ),
    ),
    textDirection: TextDirection.rtl,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  );
  p.layout(maxWidth: maxWidth ?? double.infinity);
  return p;
}

/// Decodes the logo (null on failure → the shop name is drawn instead).
Future<ui.Image?> decodeLogo(Uint8List? png) async {
  if (png == null) return null;
  try {
    final codec = await ui.instantiateImageCodec(png);
    final f = await codec.getNextFrame();
    codec.dispose();
    return f.image;
  } catch (_) {
    return null;
  }
}

/// Renders [spec] to PNG bytes. [shopName] is the fallback when there is no
/// [logo]; [footerBrand] is the small line at the bottom.
Future<Uint8List> renderDocPng(
  DocImageSpec spec, {
  required String shopName,
  required String footerBrand,
  ui.Image? logo,
  DocStyle style = DocStyle.current,
  DocPalette palette = DocPalette.aljoud,
}) async {
  if (style != DocStyle.current) {
    return renderStyledDocPng(spec, style: style, shopName: shopName, footerBrand: footerBrand, logo: logo, palette: palette);
  }
  // ---- measure ----
  final secs = [
    for (final s in spec.sections)
      (
        s.heading,
        [for (final l in s.lines) _tp(l, 26, FontWeight.w400, _C.val, maxWidth: _iw - 80, lineHeight: 42)],
      ),
  ];
  var needed = 60 + 120 + 24 + 56 + 44 + 30.0; // logo, title, sub
  needed += spec.rows.length * 58 + 40;
  for (final s in secs) {
    needed += 60 + s.$2.fold(0.0, (a, p) => a + p.height) + 20;
  }
  needed += 130 + 110 + 40 + (spec.footer.split('\n').length - 1) * 42;
  if (spec.qrData != null) needed += _qrBlock;
  final h = needed < spec.minHeight ? spec.minHeight : needed;

  final rec = ui.PictureRecorder();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, _w, h));
  c.drawRect(Rect.fromLTWH(0, 0, _w, h), Paint()..color = _C.bg);

  // Draws [p] with its baseline at [base]; [x] is the anchor edge.
  void put(TextPainter p, double x, double base, {String align = 'right'}) {
    final top = base - p.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final left = align == 'left' ? x : align == 'center' ? x - p.width / 2 : x - p.width;
    p.paint(c, Offset(left, top));
  }

  void txt(String t, double x, double base, double size, FontWeight w, Color col, {String align = 'right'}) =>
      put(_tp(t, size, w, col), x, base, align: align);

  void rrect(double x, double y, double w, double hh, double r, {Color? fill, Color? stroke}) {
    final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, hh), Radius.circular(r));
    if (fill != null) c.drawRRect(rect, Paint()..color = fill);
    if (stroke != null) {
      c.drawRRect(
        rect,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  // ---- header ----
  var y = 60.0;
  if (logo != null) {
    final lh = 120.0, lw = lh * logo.width / logo.height;
    c.drawImageRect(
      logo,
      Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
      Rect.fromLTWH((_w - lw) / 2, y, lw, lh),
      Paint()..filterQuality = FilterQuality.high,
    );
  } else {
    txt(shopName, _w / 2, y + 100, 84, FontWeight.w700, _C.val, align: 'center');
  }
  y += 120 + 24;
  txt(spec.title, _w / 2, y + 40, 40, FontWeight.w700, _C.dark, align: 'center');
  y += 56;
  txt(spec.sub, _w / 2, y + 30, 26, FontWeight.w400, _C.label, align: 'center');
  y += 44 + 30;

  // ---- rows card ----
  final cardTop = y, cardH = spec.rows.length * 58 + 20.0;
  rrect(_p, y, _iw, cardH, 22, fill: _C.card, stroke: _C.line);
  y += 10;
  for (var i = 0; i < spec.rows.length; i++) {
    if (i > 0) {
      c.drawLine(
        Offset(_p + 24, y),
        Offset(_w - _p - 24, y),
        Paint()
          ..color = _C.soft
          ..strokeWidth = 2,
      );
    }
    final v = _tp(spec.rows[i].$2, 28, FontWeight.w700, _C.val);
    final l = _tp(spec.rows[i].$1, 26, FontWeight.w400, _C.label, maxLines: 1, maxWidth: _iw - 60 - v.width - 24);
    put(l, _w - _p - 30, y + 39);
    put(v, _p + 30, y + 39, align: 'left');
    y += 58;
  }
  y = cardTop + cardH + 20;

  // ---- sections ----
  for (final s in secs) {
    final body = s.$2.fold(0.0, (a, p) => a + p.height);
    rrect(_p, y, _iw, 60 + body, 22, fill: _C.card, stroke: _C.line);
    txt(s.$1, _w - _p - 30, y + 42, 26, FontWeight.w700, _C.dark);
    var acc = y + 42; // heading baseline
    for (final p in s.$2) {
      final base = acc + 42;
      p.paint(c, Offset(_w - _p - 40 - p.width, base - p.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
      acc += p.height;
    }
    y += 60 + body + 20;
  }

  // ---- total ----
  rrect(_p, y, _iw, 110, 22, fill: _C.soft, stroke: _C.line);
  txt(spec.totalLabel, _w - _p - 30, y + 68, 32, FontWeight.w700, _C.dark);
  txt(spec.totalValue, _p + 30, y + 72, 46, FontWeight.w700, _C.val, align: 'left');
  y += 130;
  final footLines = spec.footer.split('\n');
  for (var i = 0; i < footLines.length; i++) {
    txt(footLines[i], _w / 2, y + 50 + i * 42, i == 0 ? 30 : 26, FontWeight.w500, _C.gold, align: 'center');
  }
  if (spec.qrData != null) {
    final qy = y + 50 + (footLines.length - 1) * 42 + 40;
    final x0 = (_w - _qrSide) / 2;
    rrect(x0 - 14, qy - 14, _qrSide + 28, _qrSide + 28, 18, fill: const Color(0xFFFFFFFF), stroke: _C.line);
    c.save();
    c.translate(x0, qy);
    QrPainter(
      data: spec.qrData!,
      version: QrVersions.auto,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: _C.dark),
      dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: _C.dark),
    ).paint(c, const Size(_qrSide, _qrSide));
    c.restore();
  }
  c.drawLine(
    Offset(_p, h - 40),
    Offset(_w - _p, h - 40),
    Paint()
      ..color = _C.line
      ..strokeWidth = 1.5,
  );
  txt(footerBrand, _w / 2, h - 12, 20, FontWeight.w400, _C.label, align: 'center');

  final img = await rec.endRecording().toImage(_w.toInt(), h.ceil());
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bd!.buffer.asUint8List();
}
