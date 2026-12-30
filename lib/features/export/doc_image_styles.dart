/// The two new invoice looks of the Saudi base (مجوهرات الجود), drawn with the
/// shop's own colours. Dar Dahab keeps the ivory look of `doc_image.dart`.
///
/// * [DocStyle.classic]: centred, a double gold frame with corner diamonds,
///   dotted leaders between label and value, a double-ruled total and a
///   round gold seal beside the QR.
/// * [DocStyle.modern]: a dark header band with the gold logo, a clean
///   striped table, gold accent bars on the sections and a dark total band.
///
/// Both show exactly the fields of [DocImageSpec] (same data as today).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/config/shop_config.dart' show ShopColors;
import '../../core/theme/app_theme.dart' show AppFonts;
import 'doc_image.dart';
import '../../core/widgets/lira_text.dart';

/// Colours of a styled document, from the shop's light palette.
class DocPalette {
  const DocPalette({
    required this.bg,
    required this.card,
    required this.line,
    required this.soft,
    required this.text,
    required this.label,
    required this.value,
    required this.gold,
  });

  factory DocPalette.of(ShopColors c) =>
      DocPalette(bg: c.bg, card: c.card, line: c.line, soft: c.soft, text: c.text, label: c.label, value: c.value, gold: c.primary);

  /// Al-Joud's palette (shops/al_joud/shop.json), used when none is given.
  static const aljoud = DocPalette(
    bg: Color(0xFFF6F4F0),
    card: Color(0xFFFCFBF9),
    line: Color(0xFFD5CFC6),
    soft: Color(0xFFECE8E1),
    text: Color(0xFF24221F),
    label: Color(0xFF625C55),
    value: Color(0xFF3A3632),
    gold: Color(0xFFC9A04A),
  );

  final Color bg, card, line, soft, text, label, value, gold;
}

const double _w = 1080;

TextPainter _tp(String text, double size, FontWeight weight, Color color, {double? maxWidth, int? maxLines, double? lineHeight, double spacing = 0}) {
  // «ل.س» small on the left of its number (owner, 2026-12-30); these looks
  // are the Saudi base's only.
  final lira = liraLeftSpans(text, size: size, symColor: color, always: true);
  final p = TextPainter(
    text: TextSpan(
      text: lira == null ? text : null,
      children: lira,
      style: TextStyle(
        fontFamily: AppFonts.body,
        fontFamilyFallback: const [AppFonts.heading, AppFonts.numbers],
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: spacing,
        height: lineHeight == null ? null : lineHeight / size,
      ),
    ),
    textDirection: TextDirection.rtl,
    textAlign: TextAlign.right,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  );
  p.layout(maxWidth: maxWidth ?? double.infinity);
  return p;
}

/// Shared drawing helpers on one canvas.
class _Draw {
  _Draw(this.c);
  final Canvas c;

  /// Draws [p] with its baseline at [base]; [x] is the anchor edge.
  void put(TextPainter p, double x, double base, {String align = 'right'}) {
    final top = base - p.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final left = align == 'left' ? x : align == 'center' ? x - p.width / 2 : x - p.width;
    p.paint(c, Offset(left, top));
  }

  void txt(String t, double x, double base, double size, FontWeight w, Color col, {String align = 'right', double spacing = 0}) =>
      put(_tp(t, size, w, col, spacing: spacing), x, base, align: align);

  void rrect(double x, double y, double w, double h, double r, {Color? fill, Color? stroke, double sw = 2}) {
    final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));
    if (fill != null) c.drawRRect(rect, Paint()..color = fill);
    if (stroke != null) {
      c.drawRRect(
        rect,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw,
      );
    }
  }

  void line(double x1, double y1, double x2, double y2, Color col, double sw) => c.drawLine(
    Offset(x1, y1),
    Offset(x2, y2),
    Paint()
      ..color = col
      ..strokeWidth = sw,
  );

  /// Dotted line from [x1] to [x2] at [y].
  void dots(double x1, double x2, double y, Color col) {
    final p = Paint()..color = col;
    for (var x = x1; x <= x2; x += 10) {
      c.drawCircle(Offset(x, y), 1.6, p);
    }
  }

  /// Small diamond centred on ([x], [y]).
  void diamond(double x, double y, double r, Color col) {
    final path = Path()
      ..moveTo(x, y - r)
      ..lineTo(x + r, y)
      ..lineTo(x, y + r)
      ..lineTo(x - r, y)
      ..close();
    c.drawPath(path, Paint()..color = col);
  }

  void logo(ui.Image img, double cx, double y, double h, {double? left}) {
    final lw = h * img.width / img.height;
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(left ?? cx - lw / 2, y, lw, h),
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  void qr(String data, double x, double y, double side, Color col) {
    c.save();
    c.translate(x, y);
    QrPainter(
      data: data,
      version: QrVersions.auto,
      errorCorrectionLevel: QrErrorCorrectLevel.M,
      eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: col),
      dataModuleStyle: QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: col),
    ).paint(c, Size(side, side));
    c.restore();
  }
}

/// A value of digits and spaces only (a phone number) kept left-to-right, so
/// «0944 123 456» is not drawn as «456 123 0944».
String _ltr(String v) => RegExp(r'^[0-9+ ()-]+$').hasMatch(v) && v.contains(' ') ? '\u2066$v\u2069' : v;

Future<Uint8List> _png(ui.PictureRecorder rec, double h) async {
  final img = await rec.endRecording().toImage(_w.toInt(), h.ceil());
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bd!.buffer.asUint8List();
}

/// Renders [spec] in [style] (not [DocStyle.current]).
Future<Uint8List> renderStyledDocPng(
  DocImageSpec spec, {
  required DocStyle style,
  required String shopName,
  required String footerBrand,
  ui.Image? logo,
  DocPalette palette = DocPalette.aljoud,
}) => style == DocStyle.modern
    ? _modern(spec, shopName: shopName, footerBrand: footerBrand, logo: logo, k: palette)
    : _classic(spec, shopName: shopName, footerBrand: footerBrand, logo: logo, k: palette);

// ---------------------------------------------------------------- classic

Future<Uint8List> _classic(DocImageSpec spec, {required String shopName, required String footerBrand, ui.Image? logo, required DocPalette k}) async {
  const m = 96.0, iw = _w - 2 * m; // content inside the frame
  final secs = [
    for (final s in spec.sections) (s.heading, [for (final l in s.lines) _tp(l, 26, FontWeight.w400, k.value, maxWidth: iw - 40, lineHeight: 42)]),
  ];
  final foot = spec.footer.split('\n');
  const seal = 200.0;
  var needed = 70 + 130 + 30 + 56 + 50 + 40.0; // logo, title, sub
  needed += spec.rows.length * 62 + 30;
  for (final s in secs) {
    needed += 64 + s.$2.fold(0.0, (a, p) => a + p.height) + 24;
  }
  needed += 128 + 30 + foot.length * 44 + 30 + seal + 40 + 90;
  final h = math.max(needed, spec.minHeight);

  final rec = ui.PictureRecorder();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, _w, h));
  final d = _Draw(c);
  c.drawRect(Rect.fromLTWH(0, 0, _w, h), Paint()..color = k.bg);

  // Frame: a strong outer rule, a fine inner one, diamonds in the corners.
  d.rrect(28, 28, _w - 56, h - 56, 6, stroke: k.gold, sw: 4);
  d.rrect(42, 42, _w - 84, h - 84, 4, stroke: k.gold, sw: 1.5);
  for (final p in [const Offset(42, 42), Offset(_w - 42, 42), Offset(42, h - 42), Offset(_w - 42, h - 42)]) {
    d.diamond(p.dx, p.dy, 11, k.gold);
    d.diamond(p.dx, p.dy, 5, k.bg);
  }

  // Header.
  var y = 74.0;
  if (logo != null) {
    d.logo(logo, _w / 2, y, 130);
  } else {
    d.txt(shopName, _w / 2, y + 100, 80, FontWeight.w700, k.value, align: 'center');
  }
  y += 130 + 30;
  final title = _tp(spec.title, 40, FontWeight.w700, k.text);
  d.put(title, _w / 2, y + 40, align: 'center');
  final tl = _w / 2 - title.width / 2 - 28, tr = _w / 2 + title.width / 2 + 28;
  d.line(m + 40, y + 26, tl, y + 26, k.gold, 1.5);
  d.line(tr, y + 26, _w - m - 40, y + 26, k.gold, 1.5);
  d.diamond(tl + 10, y + 26, 6, k.gold);
  d.diamond(tr - 10, y + 26, 6, k.gold);
  y += 56;
  d.txt(spec.sub, _w / 2, y + 32, 24, FontWeight.w500, k.label, align: 'center', spacing: .5);
  y += 50 + 40;

  // Rows: label … dotted leader … value.
  d.line(m, y, _w - m, y, k.gold, 1.5);
  y += 10;
  for (final r in spec.rows) {
    final v = _tp(_ltr(r.$2), 28, FontWeight.w700, k.value);
    final l = _tp(r.$1, 26, FontWeight.w400, k.label, maxLines: 1, maxWidth: iw - v.width - 60);
    d.put(l, _w - m - 8, y + 40);
    d.put(v, m + 8, y + 40, align: 'left');
    d.dots(m + 8 + v.width + 16, _w - m - 8 - l.width - 16, y + 34, k.line);
    y += 62;
  }
  y += 4;
  d.line(m, y, _w - m, y, k.gold, 1.5);
  y += 26;

  // Sections: centred heading between short gold rules, lines on the right.
  for (final s in secs) {
    final head = _tp(s.$1, 26, FontWeight.w700, k.text);
    d.put(head, _w / 2, y + 36, align: 'center');
    d.line(_w / 2 - head.width / 2 - 90, y + 26, _w / 2 - head.width / 2 - 18, y + 26, k.gold, 1.5);
    d.line(_w / 2 + head.width / 2 + 18, y + 26, _w / 2 + head.width / 2 + 90, y + 26, k.gold, 1.5);
    var acc = y + 64;
    for (final p in s.$2) {
      p.paint(c, Offset(_w - m - 20 - p.width, acc - 8));
      acc += p.height;
    }
    y = acc + 24;
  }

  // Total: double gold rule.
  d.rrect(m, y, iw, 110, 10, fill: k.card, stroke: k.gold, sw: 2.5);
  d.rrect(m + 8, y + 8, iw - 16, 94, 6, stroke: k.gold, sw: 1);
  d.txt(spec.totalLabel, _w - m - 34, y + 68, 32, FontWeight.w700, k.text);
  d.txt(spec.totalValue, m + 34, y + 72, 46, FontWeight.w700, k.value, align: 'left');
  y += 110 + 40;

  // Golden message.
  for (var i = 0; i < foot.length; i++) {
    d.txt(foot[i], _w / 2, y + 30 + i * 44, i == 0 ? 30 : 25, i == 0 ? FontWeight.w600 : FontWeight.w500, k.gold, align: 'center');
  }
  y += 30 + (foot.length - 1) * 44 + 40;

  // Seal (and the QR beside it).
  final hasQr = spec.qrData != null;
  final sealCx = hasQr ? _w / 2 + 170 : _w / 2, sealCy = y + seal / 2;
  final ring = Paint()
    ..color = k.gold
    ..style = PaintingStyle.stroke;
  c.drawCircle(Offset(sealCx, sealCy), seal / 2, ring..strokeWidth = 4);
  c.drawCircle(Offset(sealCx, sealCy), seal / 2 - 12, ring..strokeWidth = 1.5);
  c.drawCircle(Offset(sealCx, sealCy), seal / 2 - 44, ring..strokeWidth = 1.5);
  for (var i = 0; i < 24; i++) {
    final a = i * math.pi / 12;
    d.diamond(sealCx + math.cos(a) * (seal / 2 - 28), sealCy + math.sin(a) * (seal / 2 - 28), 3.5, k.gold);
  }
  if (logo != null) {
    final lh = seal - 120, lw = lh * logo.width / logo.height;
    d.logo(logo, sealCx, sealCy - lh / 2, math.min(lh, lh * (seal - 110) / lw));
  } else {
    d.diamond(sealCx, sealCy, 18, k.gold);
  }
  if (hasQr) {
    const side = 180.0;
    final x0 = _w / 2 - 170 - side / 2;
    d.rrect(x0 - 12, sealCy - side / 2 - 12, side + 24, side + 24, 8, fill: const Color(0xFFFFFFFF), stroke: k.gold, sw: 1.5);
    d.qr(spec.qrData!, x0, sealCy - side / 2, side, k.text);
  }

  d.txt(footerBrand, _w / 2, h - 66, 20, FontWeight.w500, k.label, align: 'center', spacing: 1);
  return _png(rec, h);
}

// ---------------------------------------------------------------- modern

Future<Uint8List> _modern(DocImageSpec spec, {required String shopName, required String footerBrand, ui.Image? logo, required DocPalette k}) async {
  const p = 60.0, iw = _w - 2 * p, band = 250.0;
  const light = Color(0xFFF3EEE6);
  final secs = [
    for (final s in spec.sections) (s.heading, [for (final l in s.lines) _tp(l, 26, FontWeight.w400, k.value, maxWidth: iw - 70, lineHeight: 42)]),
  ];
  final foot = spec.footer.split('\n');
  const qrSide = 190.0;
  var needed = band + 50.0;
  needed += 60 + spec.rows.length * 58 + 30;
  for (final s in secs) {
    needed += 58 + s.$2.fold(0.0, (a, x) => a + x.height) + 26;
  }
  needed += 120 + 40 + foot.length * 44 + 30;
  if (spec.qrData != null) needed += qrSide + 50;
  needed += 80;
  final h = math.max(needed, spec.minHeight);

  final rec = ui.PictureRecorder();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, _w, h));
  final d = _Draw(c);
  c.drawRect(Rect.fromLTWH(0, 0, _w, h), Paint()..color = k.card);

  // Dark header band: title on the right, gold logo on the left.
  c.drawRect(const Rect.fromLTWH(0, 0, _w, band), Paint()..color = k.text);
  c.drawRect(const Rect.fromLTWH(0, band, _w, 8), Paint()..color = k.gold);
  if (logo != null) {
    d.logo(logo, 0, 55, 140, left: p);
  } else {
    d.txt(shopName, p, 150, 60, FontWeight.w700, k.gold, align: 'left');
  }
  d.put(_tp(spec.title, 42, FontWeight.w700, light, maxLines: 2, maxWidth: iw - 340), _w - p, 120);
  d.put(_tp(spec.sub, 24, FontWeight.w500, k.gold, maxLines: 1, maxWidth: iw - 340), _w - p, 172);
  var y = band + 8 + 44.0;

  // Table: a header row, then striped rows.
  final tableH = 56 + spec.rows.length * 58.0;
  c.save();
  c.clipRRect(RRect.fromRectAndRadius(Rect.fromLTWH(p, y, iw, tableH), const Radius.circular(16)));
  c.drawRect(Rect.fromLTWH(p, y, iw, 56), Paint()..color = k.soft);
  for (var i = 0; i < spec.rows.length; i++) {
    if (i.isOdd) c.drawRect(Rect.fromLTWH(p, y + 56 + i * 58, iw, 58), Paint()..color = k.bg);
  }
  c.restore();
  d.rrect(p, y, iw, tableH, 16, stroke: k.line, sw: 1.5);
  d.txt('البيان', _w - p - 30, y + 38, 22, FontWeight.w700, k.label);
  d.txt('التفاصيل', p + 30, y + 38, 22, FontWeight.w700, k.label, align: 'left');
  var ry = y + 56;
  for (final r in spec.rows) {
    final v = _tp(_ltr(r.$2), 28, FontWeight.w700, k.value);
    final l = _tp(r.$1, 26, FontWeight.w400, k.label, maxLines: 1, maxWidth: iw - 60 - v.width - 24);
    d.put(l, _w - p - 30, ry + 39);
    d.put(v, p + 30, ry + 39, align: 'left');
    ry += 58;
  }
  y += tableH + 30;

  // Sections: gold accent bar on the right edge.
  for (final s in secs) {
    final body = s.$2.fold(0.0, (a, x) => a + x.height);
    final sh = 58 + body;
    d.rrect(p, y, iw, sh, 14, fill: k.bg);
    d.rrect(_w - p - 6, y + 14, 6, sh - 28, 3, fill: k.gold);
    d.txt(s.$1, _w - p - 30, y + 40, 26, FontWeight.w700, k.text);
    var acc = y + 54;
    for (final x in s.$2) {
      x.paint(c, Offset(_w - p - 34 - x.width, acc - 4));
      acc += x.height;
    }
    y += sh + 26;
  }

  // Total band.
  d.rrect(p, y, iw, 120, 18, fill: k.text);
  d.txt(spec.totalLabel, _w - p - 34, y + 74, 32, FontWeight.w700, light);
  d.txt(spec.totalValue, p + 34, y + 78, 48, FontWeight.w700, k.gold, align: 'left');
  y += 120 + 40;

  // Golden message.
  for (var i = 0; i < foot.length; i++) {
    d.txt(foot[i], _w / 2, y + 30 + i * 44, i == 0 ? 30 : 25, i == 0 ? FontWeight.w600 : FontWeight.w500, k.gold, align: 'center');
  }
  y += 30 + (foot.length - 1) * 44 + 40;

  if (spec.qrData != null) {
    final x0 = (_w - qrSide) / 2;
    d.rrect(x0 - 14, y - 14, qrSide + 28, qrSide + 28, 16, fill: const Color(0xFFFFFFFF), stroke: k.line, sw: 1.5);
    d.qr(spec.qrData!, x0, y, qrSide, k.text);
  }

  c.drawRect(Rect.fromLTWH(0, h - 56, _w, 56), Paint()..color = k.text);
  d.txt(footerBrand, _w / 2, h - 20, 20, FontWeight.w500, k.gold, align: 'center', spacing: 1);
  return _png(rec, h);
}
