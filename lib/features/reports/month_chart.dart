/// 6-month net-grams bar chart (tap a bar to open that month).
library;

import 'package:material_ui/material_ui.dart';

import '../../core/config/shop_config.dart';
import '../../core/theme/app_theme.dart';
import '../../data/data.dart';
import 'report_stats.dart';

class MonthChart extends StatelessWidget {
  const MonthChart({super.key, required this.months, required this.selected, required this.onSelect});
  final List<({String ym, double net})> months;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      label: 'صافي الربح الشهري',
      child: AspectRatio(
        aspectRatio: 340 / 190,
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              // Oldest month is on the right (RTL).
              final slot = box.maxWidth / 6;
              final i = 5 - (d.localPosition.dx / slot).floor().clamp(0, 5);
              onSelect(months[i].ym);
            },
            child: CustomPaint(painter: _ChartPainter(months, selected, c)),
          ),
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.months, this.selected, this.c);
  final List<({String ym, double net})> months;
  final String selected;
  final ShopColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 340;
    canvas.scale(k);
    const w = 340.0, h = 190.0, top = 26.0, bot = 150.0;
    final vals = months.map((m) => m.net).toList();
    final mx = vals.fold(0.5, (a, v) => v.abs() > a ? v.abs() : a);
    final hasNeg = vals.any((v) => v < 0);
    final zero = hasNeg ? (top + bot) / 2 : bot;
    final scale = (hasNeg ? (bot - top) / 2 : (bot - top)) / mx;
    const bw = 34.0;
    final gap = (w - 12 - bw * 6) / 5;
    canvas.drawLine(const Offset(4, 0).translate(0, zero), Offset(w - 4, zero), Paint()..color = c.line);
    void text(String t, double cx, double y, double size, Color col, FontWeight fw, {bool num = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
            fontFamily: num ? AppFonts.numbers : AppFonts.body,
            fontSize: size,
            color: col,
            fontWeight: fw,
          ),
        ),
        textDirection: num ? TextDirection.ltr : TextDirection.rtl,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, y - tp.height * .78));
    }

    for (var i = 0; i < months.length; i++) {
      final m = months[i], v = m.net, sel = m.ym == selected;
      final x = w - 6 - bw - i * (bw + gap);
      final bh = v == 0 ? 0.0 : (v.abs() * scale < 2 ? 2.0 : v.abs() * scale);
      final y = v >= 0 ? zero - bh : zero;
      final col = v < 0 ? const Color(0xFFA32D2D) : sel ? c.primary : const Color(0xFFE2D2A8);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, bw, bh), const Radius.circular(7)), Paint()..color = col);
      text(v == 0 ? '0' : f4(v), x + bw / 2, v >= 0 ? y - 6 : y + bh + 13, 10, c.value, FontWeight.w600, num: true);
      final p = m.ym.split('-').map(int.parse).toList();
      text(shortMonth(p[1]), x + bw / 2, h - 24, 10, sel ? c.text : c.label, sel ? FontWeight.w700 : FontWeight.w400);
      text('${p[0]}', x + bw / 2, h - 10, 9, c.label, FontWeight.w400, num: true);
    }
  }

  @override
  bool shouldRepaint(_ChartPainter o) => o.months != months || o.selected != selected;
}
