/// «شاشة الأسعار»: the shop's gold prices for a TV on its wall.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/dates.dart' show hmOf;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart';
import 'show_app.dart' show KeepAwake;
import 'showcase_page.dart' show LinkRow, showUrl;

/// The designs a shop can pick: key → name and builder. Each shop may get its
/// own; the first is a draft until he chooses (2026-12-27). A key this version
/// does not know shows the first.
final boardDesigns = <String, (String, Widget Function(BoardData))>{
  '': (tr('التصميم المبدئي'), (d) => PriceBoard(d)),
};
Widget priceBoard(BoardData d, {String design = ''}) => (boardDesigns[design] ?? boardDesigns['']!).$2(d);

/// What every design is given.
class BoardData {
  const BoardData({
    required this.gold,
    required this.at,
    required this.logo,
    required this.currency,
    this.dark = true,
    this.shopName = '',
    this.lira = false,
    this.fx,
    this.ounce,
    this.history = const [],
  });

  /// (buy, sell) of a gram, as shown.
  final Map<int, (double, double)> gold;

  /// When the price was read.
  final DateTime? at;
  final Widget logo;
  final String currency;
  final bool dark;

  /// «أسعار {shopName} اليوم»; '' = «أسعار اليوم».
  final String shopName;

  /// The Syrian market: prices in lira (grouped, no decimals shown when whole).
  final bool lira;

  /// (buy, sell) of the dollar in [currency] (the Syrian market's «الدولار» row).
  final (double, double)? fx;

  /// Dollars per troy ounce.
  final double? ounce;

  /// 21-karat sell over the last day, oldest first (the chart).
  final List<(DateTime, double)> history;
}

/// Karats on the screen; 21 and 18 are the larger rows.
const boardKarats = [24, 22, 21, 18];
const _key = {21, 18};

/// Dar Dahab's TV screen (`shops/dar_dahab/screen`, REFERENCE §34/§36) for
/// the Saudi base app (owner, 2026-12-28): the logo with its shine, the clock,
/// the shop's prices with the ounce above them and their chart beside them,
/// on a 1920 × 1080 stage that fits any screen. «داكنة» = Dar Dahab's dark
/// screen; «ألوان المحل» = the shop's own colours.
class PriceBoard extends StatefulWidget {
  const PriceBoard(this.data, {super.key});
  final BoardData data;

  @override
  State<PriceBoard> createState() => _PriceBoardState();
}

class _PriceBoardState extends State<PriceBoard> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _t;
  }

  @override
  void dispose() {
    _t.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop, data = widget.data, dark = data.dark;
    final p = dark
        ? const BoardPalette(bg: Color(0xFF1E1613), card: Color(0xFF2B1F1A), text: Color(0xFFF0E8DC), gold: Color(0xFFC9A44A), muted: Color(0xFFA8978A), edge: Color(0xFF4A332C), row: Color(0xFF3A2A24), sub: Color(0xFFCFC3B5))
        : BoardPalette(bg: c.bg, card: c.card, text: c.value, gold: c.primary, muted: c.label, edge: c.line, row: c.soft, sub: c.text);
    TextStyle st(double size, Color color, {FontWeight w = FontWeight.w700, bool num = false}) =>
        TextStyle(fontFamily: num ? AppFonts.numbers : AppFonts.body, fontSize: size, height: 1.2, color: color, fontWeight: w);
    String money(double v) => data.lira ? fmtL(v) : f2(v);
    final two = boardKarats.any((k) => data.gold[k] != null && data.gold[k]!.$1 != data.gold[k]!.$2);
    final now = DateTime.now();
    final h12 = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final clock = '$h12:${now.minute.toString().padLeft(2, '0')}', half = now.hour < 12 ? tr('ص') : tr('م');

    Widget value(double? v, {required bool key}) => v == null
        ? Text('—', style: st(key ? 46 : 32, p.muted))
        : Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(money(v), textDirection: TextDirection.ltr, style: st(key ? 46 : 32, key ? p.text : p.sub, num: true)),
              const SizedBox(width: 8),
              Text(data.currency, style: st(key ? 20 : 16, p.muted, w: FontWeight.w500)),
            ],
          );
    Widget cells(String label, (double, double)? v, {required bool key}) => Expanded(
      flex: key ? 15 : 10,
      child: Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.row))),
        child: Row(
          children: [
            SizedBox(width: 120, child: Text(label, style: st(key ? 36 : 27, key ? p.gold : p.muted))),
            const SizedBox(width: 14),
            if (two) ...[
              Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: value(v?.$2, key: key)))),
              const SizedBox(width: 14),
              Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: value(v?.$1, key: key)))),
            ] else
              Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: value(v?.$2, key: key)))),
          ],
        ),
      ),
    );
    final karats = [for (final k in boardKarats) if (data.gold[k] != null) k];
    final card = BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: p.edge));
    final foot = [
      tx('سعر الغرام دون المصنعية', 'سعر الجرام دون المصنعية'),
      if (data.at != null) tr('آخر تحديث {0}', [hmOf(data.at!.toLocal())]),
    ].join(' · ');

    final stage = Container(
      width: 1920,
      height: 1080,
      color: p.bg,
      padding: const EdgeInsets.all(18),
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), border: Border.all(color: p.gold, width: 2)),
        child: Column(
          children: [
            // Logo · title · clock.
            Container(
              height: 150,
              padding: const EdgeInsets.symmetric(horizontal: 50),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.edge))),
              child: Row(
                children: [
                  SizedBox(height: 110, width: 320, child: FittedBox(alignment: AlignmentDirectional.centerStart, child: data.logo)),
                  Expanded(child: Text(tr('سعر الذهب مباشر'), textAlign: TextAlign.center, style: st(40, p.gold))),
                  SizedBox(
                    width: 320,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // 12 hours with ص / م, as Dar Dahab's screen (the
                        // numbers' font has no Arabic letters).
                        Row(
                          key: const ValueKey('boardClock'),
                          mainAxisSize: MainAxisSize.min,
                          textDirection: TextDirection.ltr,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(clock, style: st(44, p.text, num: true)),
                            const SizedBox(width: 10),
                            Text(half, style: st(34, p.text)),
                          ],
                        ),
                        Text('${daysAr[now.weekday % 7]} ${now.day} ${monthsAr[now.month - 1]} ${now.year}', style: st(22, p.muted, w: FontWeight.w400)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The shop's prices.
                    Container(
                      width: 760,
                      padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
                      decoration: card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(data.shopName.isEmpty ? tr('أسعار اليوم') : tr('أسعار {0} اليوم', [data.shopName]), maxLines: 1, overflow: TextOverflow.ellipsis, style: st(30, p.gold)),
                          Container(
                            height: 150,
                            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.edge))),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 18),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(tr('الأونصة'), style: st(34, p.gold)),
                                      Text(tr('بالدولار'), style: st(18, p.muted, w: FontWeight.w400)),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Align(
                                      alignment: AlignmentDirectional.bottomEnd,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(data.ounce == null ? '—' : '${f2(data.ounce)} \$', key: const ValueKey('boardOunce'), textDirection: TextDirection.ltr, style: st(64, p.text, num: true)),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 4),
                            child: Row(
                              children: [
                                SizedBox(width: 120, child: Text(tx('الغرام', 'الجرام'), style: st(22, p.muted, w: FontWeight.w500))),
                                const SizedBox(width: 14),
                                if (two) ...[
                                  Expanded(child: Text(tx('مبيع', 'بيع'), style: st(22, p.muted, w: FontWeight.w500))),
                                  const SizedBox(width: 14),
                                  Expanded(child: Text(tr('شراء'), style: st(22, p.muted, w: FontWeight.w500))),
                                ] else
                                  Expanded(child: Text(tr('السعر'), style: st(22, p.muted, w: FontWeight.w500))),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final k in karats) cells(tr('عيار {0}', [k]), data.gold[k], key: _key.contains(k)),
                                if (data.fx != null) cells(tr('الدولار'), data.fx, key: false),
                              ],
                            ),
                          ),
                          Padding(padding: const EdgeInsets.only(top: 8), child: Text(foot, style: st(17, p.muted, w: FontWeight.w400))),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    // The chart: 21 karat over the last day.
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(28, 22, 28, 22),
                        decoration: card,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(tr('عيار 21 · آخر 24 ساعة'), style: st(26, p.gold)),
                            const SizedBox(height: 12),
                            Expanded(
                              child: data.history.length < 2
                                  ? Center(child: Text(tr('يظهر الرسم بعد أول تحديثات للسعر'), style: st(22, p.muted, w: FontWeight.w400)))
                                  : CustomPaint(
                                      key: const ValueKey('boardChart'),
                                      painter: _ChartPainter(data.history, line: p.gold, grid: p.row, label: st(18, p.muted, w: FontWeight.w400, num: true), format: data.lira ? (v) => fmtL(v.round()) : f2),
                                      size: Size.infinite,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Material(color: p.bg, child: Center(child: FittedBox(child: stage)));
  }
}

/// The screen's colours.
class BoardPalette {
  const BoardPalette({required this.bg, required this.card, required this.text, required this.gold, required this.muted, required this.edge, required this.row, required this.sub});
  final Color bg, card, text, gold, muted, edge, row, sub;
}

/// A plain line (no fill, no glow) with three level lines and their values.
class _ChartPainter extends CustomPainter {
  _ChartPainter(this.points, {required this.line, required this.grid, required this.label, required this.format});
  final List<(DateTime, double)> points;
  final Color line, grid;
  final TextStyle label;
  final String Function(double) format;

  @override
  void paint(Canvas canvas, Size size) {
    var lo = points.map((p) => p.$2).reduce((a, b) => a < b ? a : b), hi = points.map((p) => p.$2).reduce((a, b) => a > b ? a : b);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final pad = (hi - lo) * .12;
    lo -= pad;
    hi += pad;
    const gutter = 150.0; // the values, on the left
    final w = size.width - gutter, h = size.height;
    final t0 = points.first.$1.millisecondsSinceEpoch, t1 = points.last.$1.millisecondsSinceEpoch;
    final span = (t1 - t0) == 0 ? 1 : t1 - t0;
    double x(DateTime t) => gutter + (t.millisecondsSinceEpoch - t0) / span * w;
    double y(double v) => h - (v - lo) / (hi - lo) * h;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1.5;
    for (final f in [0.0, .5, 1.0]) {
      final v = lo + pad + (hi - lo - 2 * pad) * f;
      final yy = y(v);
      canvas.drawLine(Offset(gutter, yy), Offset(size.width, yy), gridPaint);
      final tp = TextPainter(text: TextSpan(text: format(v), style: label), textDirection: TextDirection.ltr)..layout(maxWidth: gutter - 12);
      tp.paint(canvas, Offset(gutter - 12 - tp.width, yy - tp.height / 2));
    }
    final path = Path()..moveTo(x(points.first.$1), y(points.first.$2));
    for (final p in points.skip(1)) {
      path.lineTo(x(p.$1), y(p.$2));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final last = points.last;
    canvas.drawCircle(Offset(x(last.$1), y(last.$2)), 8, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.points != points || old.line != line || old.grid != grid;
}

/// The shop's stored prices of the market of now, newest first (the chart).
final _historyProvider = StreamProvider.autoDispose<List<PriceSnapshot>>((ref) => ref.watch(priceSnapshotsRepoProvider).watchHistory(limit: 300));

/// Its page in the settings: the look, this device, and the TV's link.
class PriceBoardPage extends ConsumerWidget {
  const PriceBoardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final saved = (ref.watch(showLinksProvider).value ?? const <ShowLink>[]).where((l) => l.kind == ShowKind.prices).firstOrNull;
    final link = saved ?? ShowLink(id: newId(), kind: ShowKind.prices, token: ShowLink.newToken(ShowKind.prices));
    final ps = ref.watch(pricesStateProvider).value;
    final prefs = ref.watch(shopSettingsProvider).value;
    final history = ref.watch(_historyProvider).value ?? const <PriceSnapshot>[];
    // The market the app works in: lira in the Syrian one (the authority's
    // gram where the server stored it, else the dollar gram × the dollar,
    // as «أسعار اليوم»), the shown currency otherwise.
    final lira = HomeShop.saudi && !AppMarket.saudi;
    final conv = ps?.fx?.pick(ps.convSide);
    double? syp(double usd, double? official) => official ?? (conv == null ? null : usd * conv);
    final gold = <int, (double, double)>{
      for (final k in boardKarats)
        if (ps?.gold[k] case final p?)
          if (!lira)
            k: (LocalCur.value(p.usdBuy), LocalCur.value(p.usdSell))
          else if ((syp(p.usdBuy, p.sypBuy), syp(p.usdSell, p.sypSell)) case (final b?, final s?))
            k: (b, s),
    };
    final from = DateTime.now().subtract(const Duration(hours: 24));
    final series = <(DateTime, double)>[
      for (final h in history.reversed)
        if (h.takenAt.isAfter(from))
          if (h.gold[21] case final g?)
            if (lira ? syp(g.usdSell, g.sypSell) : LocalCur.value(g.usdSell) case final v?) (h.takenAt, v),
    ];
    final usd24 = ps?.gold[24]?.usdSell;
    void save(ShowLink l) {
      ref.read(dataBackendProvider).diamond?.saveLink(l);
      // The link page (show_page, v198) shows the currency the shop keeps in
      // its settings: keep the one in use there, as it is.
      if (prefs != null && prefs.extra['display_currency'] == null) unawaited(ref.read(settingsRepoProvider).save(prefs.withDisplayCurrency(prefs.displayCurrency)));
    }

    Widget screen() => priceBoard(design: link.design, BoardData(
      gold: gold,
      at: ps?.goldUpdatedAt,
      logo: GoldLogo(width: 300, animate: true, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
      currency: lira ? tr('ل.س') : LocalCur.sym,
      dark: link.dark,
      shopName: shop.nameAr,
      lira: lira,
      fx: lira && ps?.fx != null ? (ps!.fx!.buy, ps.fx!.sell) : null,
      ounce: usd24 == null ? null : usd24 * WorldGoldParser.gramsPerOunce,
      history: series,
    ));
    return DiamondPage(
      title: tr('شاشة الأسعار'),
      back: tr('الأسعار'),
      start: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: AspectRatio(aspectRatio: 16 / 9, child: screen())),
        ),
      ],
      end: [
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('ألوان الشاشة'), style: TextStyle(fontSize: 13, color: c.label)),
              const SizedBox(height: 8),
              Seg<bool>(options: [(true, tr('داكنة')), (false, tr('ألوان المحل'))], value: link.dark, onChanged: (v) => save(link.copyWith(dark: v))),
            ],
          ),
        ),
        if (boardDesigns.length > 1)
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('شكل الشاشة'), style: TextStyle(fontSize: 13, color: c.label)),
                const SizedBox(height: 8),
                Seg<String>(options: [for (final e in boardDesigns.entries) (e.key, e.value.$1)], value: boardDesigns.containsKey(link.design) ? link.design : '', onChanged: (v) => save(link.copyWith(design: v))),
              ],
            ),
          ),
        PillButton(
          tr('العرض على هذا الجهاز'),
          block: true,
          onPressed: () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(fullscreenDialog: true, builder: (ctx) => GestureDetector(onTap: () => Navigator.of(ctx).pop(), child: KeepAwake(child: Consumer(builder: (_, _, _) => screen())))),
          ),
        ),
        const SizedBox(height: 10),
        if (saved == null)
          PillButton(tr('إنشاء رابط للتلفاز'), key: const ValueKey('boardLink'), kind: BtnKind.ghost, block: true, onPressed: () => save(link))
        else
          LinkRow(title: tr('رابط شاشة الأسعار'), url: showUrl(shop.shopId, saved)),
        const SizedBox(height: 16),
      ],
    );
  }
}
