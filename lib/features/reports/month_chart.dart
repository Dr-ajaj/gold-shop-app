/// 6-month net-grams bar chart (tap a bar to open that month).
library;

import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/shop_config.dart';
import '../../core/theme/app_theme.dart';
import '../../data/data.dart';
import 'report_stats.dart';

/// Bar value label: 2 decimals like the rest of the app ("-234.70"), plain
/// "0" for an empty month.
String chartValue(double v) {
  final s = f2(v);
  return v == 0 ? '0' : (s == '-0.00' ? '0.00' : s);
}

class MonthChart extends StatelessWidget {
  const MonthChart({super.key, required this.months, required this.selected, required this.onSelect});
  final List<({String ym, double net})> months;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      label: tr('صافي الربح الشهري'),
      child: AspectRatio(
        aspectRatio: 340 / 190,
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final slot = box.maxWidth / 6;
              final at = (d.localPosition.dx / slot).floor().clamp(0, 5);
              // Oldest month first: on the right in Arabic, on the left in English.
              final i = Terms.english ? at : 5 - at;
              onSelect(months[i].ym);
            },
            child: CustomPaint(painter: MonthChartPainter(months, selected, c, masked: NumMask.on)),
          ),
        ),
      ),
    );
  }
}

class MonthChartPainter extends CustomPainter {
  MonthChartPainter(this.months, this.selected, this.c, {this.masked = false});
  final List<({String ym, double net})> months;
  final String selected;
  final ShopColors c;

  /// «وضع الخصوصية»: no bars and no values, only the zero line and the
  /// month names (dates are not business numbers).
  final bool masked;
  final bool english = Terms.english;

  /// Layout (in the 340×190 design box): value labels above positive bars
  /// and below negative ones stay inside [plotTop]..[labelBottom]; the month
  /// name / year row sits below it and is never overlapped.
  static const w = 340.0, h = 190.0;
  static const plotTop = 18.0; // highest bar top (label above it from ~4)
  static const posBottom = 150.0; // zero line when nothing is negative
  static const negBottom = 138.0; // lowest bar bottom (its label ends ~153)
  static const monthRow = 166.0, yearRow = 180.0;

  /// Zero line and pixels per unit for [vals]: positives grow up from the
  /// zero line, negatives down from it, each side sized to its own maximum.
  static ({double zero, double scale}) geometry(List<double> vals) {
    final pos = vals.fold(0.0, (a, v) => v > a ? v : a);
    final neg = vals.fold(0.0, (a, v) => -v > a ? -v : a);
    if (neg == 0) return (zero: posBottom, scale: (posBottom - plotTop) / (pos == 0 ? 1 : pos));
    // 2 px kept on each side for the minimum bar height of tiny values.
    const minBar = 2.0;
    final scale = (negBottom - plotTop - 2 * minBar) / (pos + neg);
    return (zero: plotTop + minBar + pos * scale, scale: scale);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / w;
    canvas.scale(k);
    final vals = masked ? List.filled(months.length, 0.0) : months.map((m) => m.net).toList();
    final g = geometry(vals);
    final zero = g.zero, scale = g.scale;
    const bw = 34.0;
    final gap = (w - 12 - bw * 6) / 5;
    canvas.drawLine(Offset(4, zero), Offset(w - 4, zero), Paint()..color = c.line);
    void text(String t, double cx, double y, double size, Color col, FontWeight fw, {bool num = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
            fontFamily: num ? AppFonts.numbers : AppFonts.body,
            fontFamilyFallback: const [AppFonts.symbols],
            fontSize: size,
            color: col,
            fontWeight: fw,
          ),
        ),
        textDirection: num ? TextDirection.ltr : appDirection,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, y - tp.height * .78));
    }

    for (var i = 0; i < months.length; i++) {
      final m = months[i], v = masked ? 0.0 : m.net, sel = m.ym == selected;
      final x = english ? 6 + i * (bw + gap) : w - 6 - bw - i * (bw + gap);
      final bh = v == 0 ? 0.0 : (v.abs() * scale < 2 ? 2.0 : v.abs() * scale);
      final y = v >= 0 ? zero - bh : zero;
      final col = v < 0 ? const Color(0xFFA32D2D) : sel ? c.primary : const Color(0xFFE2D2A8);
      if (bh > 0) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, bw, bh), const Radius.circular(7)), Paint()..color = col);
      }
      if (!masked) text(chartValue(v), x + bw / 2, v >= 0 ? y - 6 : y + bh + 13, 10, c.value, FontWeight.w600, num: true);
      final p = m.ym.split('-').map(int.parse).toList();
      text(shortMonth(p[1]), x + bw / 2, monthRow, 10, sel ? c.text : c.label, sel ? FontWeight.w700 : FontWeight.w400);
      text('${p[0]}', x + bw / 2, yearRow, 9, c.label, FontWeight.w400, num: true);
    }
    if (masked) text(NumMask.text, w / 2, (plotTop + posBottom) / 2, 16, c.label, FontWeight.w600);
  }

  @override
  bool shouldRepaint(MonthChartPainter o) => o.months != months || o.selected != selected || o.masked != masked || o.english != english;
}
