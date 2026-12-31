/// What a customer sees: the shop's screen («المعرض الحي») and a private album
/// («الألبوم الخاص»). Both need no account and know nothing but [ShowItem]s.
library;

import 'dart:async';

import 'package:gold_core/gold_core.dart' show f2, tr;
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart' show gx;

class ShowItem {
  const ShowItem({required this.name, required this.karat, required this.weight, required this.price, required this.picture});
  final String name;
  final int karat;
  final double weight;

  /// As shown, whole riyals without the sign; null = unknown now.
  final String? price;
  final Widget picture;
}

const _bar = Color(0xD9574840), _gold = Color(0xFFE9C579), _soft = Color(0xFFDCCFBF);

/// One piece at a time over the whole screen, changing by itself.
class ShowScreen extends StatefulWidget {
  const ShowScreen({super.key, required this.items, required this.logo, required this.currency, this.seconds = 10});
  final List<ShowItem> items;
  final Widget logo;
  final String currency;
  final int seconds;

  @override
  State<ShowScreen> createState() => _ShowScreenState();
}

class _ShowScreenState extends State<ShowScreen> {
  int _i = 0;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(ShowScreen old) {
    super.didUpdateWidget(old);
    if (old.seconds != widget.seconds) _start();
  }

  void _start() {
    _t?.cancel();
    _t = Timer.periodic(Duration(seconds: widget.seconds), (_) => setState(() => _i++));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = widget.items.length;
      if (n == 0) return const ColoredBox(color: Color(0xFF1C120D));
      final at = _i % n, p = widget.items[at];
      final tall = box.maxHeight > box.maxWidth;
      // Drawn for 1920 × 1080 (or a screen on its side) and scaled as one.
      final u = box.maxWidth / (tall ? 1080 : 1920);
      TextStyle st(double size, {Color color = Colors.white, FontWeight w = FontWeight.w700}) => TextStyle(fontFamily: AppFonts.body, fontSize: size * u, height: 1.3, color: color, fontWeight: w);
      Widget fact(String label, String value, String unit) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: st(34, color: _soft, w: FontWeight.w400)),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value, style: st(66).copyWith(fontFamily: AppFonts.numbers)),
              SizedBox(width: 14 * u),
              Text(unit, style: st(36, color: _soft, w: FontWeight.w400)),
            ],
          ),
        ],
      );
      final line = Container(width: 1.5 * u, height: 104 * u, margin: EdgeInsets.symmetric(horizontal: 48 * u), color: _soft.withValues(alpha: .45));
      final name = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: st(52)),
          Text(tr('عيار {0}', [p.karat]), style: st(38, color: _gold, w: FontWeight.w500)),
        ],
      );
      final weight = fact(tr('الوزن'), f2(p.weight), gx('جرام'));
      final price = fact(tr('السعر الآن'), p.price ?? '—', widget.currency);
      final logo = SizedBox(
        width: 210 * u,
        height: 140 * u,
        // One light colour, so any shop's logo reads on the bar.
        child: FittedBox(child: ColorFiltered(colorFilter: const ColorFilter.mode(Color(0xFFF6EBD8), BlendMode.srcIn), child: widget.logo)));
      return Material(
        color: const Color(0xFF1C120D),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedSwitcher(duration: const Duration(milliseconds: 900), child: SizedBox.expand(key: ValueKey(at), child: p.picture)),
            PositionedDirectional(
              start: 66 * u,
              end: 66 * u,
              bottom: 24 * u,
              child: Column(
                children: [
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: 60 * u, vertical: 30 * u),
                    decoration: BoxDecoration(color: _bar, borderRadius: BorderRadius.circular(40 * u), border: Border.all(color: _gold.withValues(alpha: .6), width: 1.5 * u)),
                    child: tall
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(children: [Expanded(child: name), logo]),
                              SizedBox(height: 20 * u),
                              Row(children: [weight, line, price]),
                            ],
                          )
                        : Row(children: [Expanded(child: name), line, weight, line, price, line, logo]),
                  ),
                  SizedBox(height: 20 * u),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < n && n <= 20; i++)
                        Container(
                          width: 34 * u,
                          height: 8 * u,
                          margin: EdgeInsets.symmetric(horizontal: 5.5 * u),
                          decoration: BoxDecoration(color: i == at ? _gold : _soft.withValues(alpha: .45), borderRadius: BorderRadius.circular(9)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The pieces chosen for one customer, in the shop's own colours.
class AlbumView extends StatelessWidget {
  const AlbumView({super.key, required this.items, required this.logo, required this.shopName, required this.customer, required this.currency});
  final List<ShowItem> items;
  final Widget logo;
  final String shopName, customer, currency;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    Widget card(ShowItem p, {required bool wide}) => Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: c.line, width: .5)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(aspectRatio: wide ? 1.5 : 1, child: p.picture),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: wide ? 20 : 16, fontWeight: FontWeight.w700, color: c.value)),
                Text(gx('عيار {0} · {1} جم', [p.karat, f2(p.weight)]), maxLines: 1, style: TextStyle(fontSize: 13, color: c.label)),
                const SizedBox(height: 6),
                FittedBox(
                  child: Text(p.price == null ? tr('اسألنا عن السعر') : '${p.price} $currency', style: TextStyle(fontSize: wide ? 22 : 17, fontWeight: FontWeight.w700, color: c.primary)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return ColoredBox(
      color: c.bg,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth.clamp(0.0, 1080.0) - 32, cols = w >= 760 ? 3 : 2;
            final half = (w - 14 * (cols - 1)) / cols;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: SizedBox(
                  width: w,
                  child: Column(
                    children: [
                      SizedBox(height: 92, child: FittedBox(child: logo)),
                      const SizedBox(height: 18),
                      Text(tr('اخترنا لك يا {0}', [customer]), textAlign: TextAlign.center, style: TextStyle(fontFamily: AppFonts.heading, fontSize: 26, fontWeight: FontWeight.w700, color: c.value)),
                      const SizedBox(height: 4),
                      Text(tr('الأسعار حسب سعر الذهب الآن'), style: TextStyle(fontSize: 13, color: c.label)),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 14,
                        runSpacing: 14,
                        children: [
                          for (final (i, p) in items.indexed)
                            // On a phone the first piece leads, and an odd last one fills its row.
                            if (cols == 2 && (i == 0 || (i == items.length - 1 && items.length.isEven))) SizedBox(width: w, child: card(p, wide: true)) else SizedBox(width: half, child: card(p, wide: false)),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(shopName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.label)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
