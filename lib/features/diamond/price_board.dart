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
import 'tv_html.dart';
import 'tv_view.dart';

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

  /// Dollars per troy ounce from the shop's own prices: shown where
  /// TradingView's live quote cannot be (Android, Windows).
  final double? ounce;
}

/// Karats on the screen; 21 and 18 are the larger rows.
const boardKarats = [24, 22, 21, 18];
const _key = {21, 18};

/// Dar Dahab's TV screen (`shops/dar_dahab/screen`, REFERENCE §34/§36) for
/// the Saudi base app (owner, 2026-12-28/29): the logo with its shine, the
/// clock, the shop's prices with TradingView's live ounce above them and its
/// live gold chart beside them, on a 1920 × 1080 stage that fits any screen.
/// A screen standing upright (a phone, a TV on its side) gets the same parts
/// one under the other on a stage 1080 wide and as tall as the screen, the chart filling the rest,
/// so nothing sits small in the middle of an empty screen (owner, 2026-12-29).
/// The live widgets need a browser (`tv_view.dart`); elsewhere the ounce is
/// the world spot price asked every few seconds (else the shop's own) and the
/// chart's card says where the live chart is. «داكنة» = Dar Dahab's dark
/// screen; «ألوان المحل» = the shop's own colours.
class PriceBoard extends StatefulWidget {
  const PriceBoard(this.data, {super.key});
  final BoardData data;

  @override
  State<PriceBoard> createState() => _PriceBoardState();
}

class _PriceBoardState extends State<PriceBoard> {
  late final Timer _t = Timer.periodic(const Duration(seconds: 10), (_) => setState(() {}));
  Timer? _spotTimer;

  /// The live spot ounce off the web, and the one before it (for its arrow).
  double? _spot, _spotBefore;

  @override
  void initState() {
    super.initState();
    _t;
    if (liveOunceFetch case final fetch?) {
      Future<void> ask() async {
        final o = await fetch();
        if (!mounted || o == null) return;
        setState(() {
          if (o != _spot) _spotBefore = _spot;
          _spot = o;
        });
      }

      unawaited(ask());
      _spotTimer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(ask()));
    }
  }

  @override
  void dispose() {
    _t.cancel();
    _spotTimer?.cancel();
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

    // Off the web: the live spot ounce when the source answers, else ours.
    final ounce = _spot ?? data.ounce;
    final up = _spot != null && _spotBefore != null && _spot! > _spotBefore!, down = _spot != null && _spotBefore != null && _spot! < _spotBefore!;
    final live = tvLive || _spot != null;

    Widget logo() => FittedBox(alignment: AlignmentDirectional.centerStart, child: data.logo);
    Widget title() => Text(tr('سعر الذهب العالمي مباشر'), textAlign: TextAlign.center, style: st(40, p.gold));
    Widget clockBox() => Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // 12 hours with ص / م, as Dar Dahab's screen (the numbers' font has
        // no Arabic letters).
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
    );

    // The ounce: TradingView's live quote (as Dar Dahab's screen, its label
    // over the quote's end), else the spot price / ours.
    Widget ounceBox() {
      final quote = tvView(tvQuote(dark: dark));
      return Container(
        height: 190,
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.edge))),
        child: Stack(
          children: [
            if (quote != null)
              Positioned.fill(child: quote)
            else
              PositionedDirectional(
                start: 0,
                end: 0,
                bottom: 14,
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.ltr,
                      children: [
                        Text(ounce == null ? '—' : '${f2(ounce)} \$', key: const ValueKey('boardOunce'), textDirection: TextDirection.ltr, style: st(64, p.text, num: true)),
                        if (up || down) ...[
                          const SizedBox(width: 12),
                          Icon(up ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded, size: 64, color: up ? const Color(0xFF4CAF7D) : const Color(0xFFE0645A)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            PositionedDirectional(
              start: 0,
              bottom: 18,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('الأونصة'), style: st(34, p.gold)),
                  Text(live ? tr('مباشر بالدولار') : tr('بالدولار'), style: st(18, p.muted, w: FontWeight.w400)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget prices() => Container(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
      decoration: card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(data.shopName.isEmpty ? tr('أسعار اليوم') : tr('أسعار {0} اليوم', [data.shopName]), maxLines: 1, overflow: TextOverflow.ellipsis, style: st(30, p.gold)),
          ounceBox(),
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
    );

    // TradingView's live gold chart, as Dar Dahab's screen.
    Widget chart() {
      final live = tvView(tvChart(dark: dark, background: dark ? p.bg : p.card, gold: p.gold, link: p.muted, timezone: data.lira ? 'Asia/Damascus' : 'Asia/Riyadh'));
      return Container(
        key: const ValueKey('boardChart'),
        padding: const EdgeInsets.all(8),
        decoration: card,
        clipBehavior: Clip.antiAlias,
        child: live ?? Center(child: Text(tr('الرسم المباشر يظهر على رابط الشاشة'), style: st(22, p.muted, w: FontWeight.w400))),
      );
    }

    Widget frame(Widget child) => Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(28), border: Border.all(color: p.gold, width: 2)),
      child: child,
    );

    // 1920 wide (or 1080 tall) and of the screen's own shape: logo · title ·
    // clock over the prices and the chart, which take what is left.
    Widget wide(double width, double height) => Container(
      width: width,
      height: height,
      color: p.bg,
      padding: const EdgeInsets.all(18),
      child: frame(
        Column(
          children: [
            Container(
              height: 150,
              padding: const EdgeInsets.symmetric(horizontal: 50),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.edge))),
              child: Row(
                children: [
                  SizedBox(height: 110, width: 320, child: logo()),
                  Expanded(child: title()),
                  SizedBox(width: 320, child: clockBox()),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 760, child: prices()),
                    const SizedBox(width: 24),
                    Expanded(child: chart()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    // 1080 wide and as tall as the screen's own shape (1920 for 9:16, more
    // for a long phone): logo and clock, the title under them, the prices
    // with the ounce at their top, and the chart filling the rest.
    Widget tall(double width, double height) => Container(
      key: const ValueKey('boardTall'),
      width: width,
      height: height,
      color: p.bg,
      padding: const EdgeInsets.all(18),
      child: frame(
        Column(
          children: [
            Container(
              height: 230,
              padding: const EdgeInsets.fromLTRB(40, 18, 40, 14),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.edge))),
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(height: 110, width: 340, child: logo()),
                        const Spacer(),
                        SizedBox(width: 340, child: clockBox()),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  title(),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: karats.length + (data.fx == null ? 0 : 1) > 4 ? 960 : 880, child: prices()),
                    const SizedBox(height: 24),
                    Expanded(child: chart()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Material(
      color: p.bg,
      child: LayoutBuilder(
        builder: (context, box) {
          // The stage takes the screen's own shape, so it fills it with no
          // empty bands, lying or upright (owner, 2026-12-30), as the TV page.
          final screen = MediaQuery.sizeOf(context);
          final w = box.hasBoundedWidth ? box.maxWidth : screen.width, h = box.hasBoundedHeight ? box.maxHeight : screen.height;
          if (w <= 0 || h <= 0) return const SizedBox.shrink();
          final (sw, sh) = boardStage(w, h);
          return Center(child: FittedBox(child: h > w ? tall(sw, sh) : wide(sw, sh)));
        },
      ),
    );
  }
}

/// The stage of a [w] × [h] screen, of the same shape: 1920 wide lying
/// (taller than 1080 when the screen is less wide than 16:9, else wider than
/// 1920), 1080 wide upright (at least 1600 tall, wider when it would not be).
(double, double) boardStage(double w, double h) {
  if (h > w) {
    final tall = 1080 * h / w;
    return tall >= 1600 ? (1080.0, tall) : (1600 * w / h, 1600.0);
  }
  final high = 1920 * h / w;
  return high >= 1080 ? (1920.0, high) : (1080 * w / h, 1080.0);
}

/// The screen's colours.
class BoardPalette {
  const BoardPalette({required this.bg, required this.card, required this.text, required this.gold, required this.muted, required this.edge, required this.row, required this.sub});
  final Color bg, card, text, gold, muted, edge, row, sub;
}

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
