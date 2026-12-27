/// «شاشة الأسعار»: the shop's gold prices for a TV on its wall.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/dates.dart' show hmOf, ymdOf;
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
  const BoardData({required this.gold, required this.at, required this.logo, required this.currency, this.dark = true});

  /// (buy, sell) of a gram, as shown.
  final Map<int, (double, double)> gold;

  /// When the price was read.
  final DateTime? at;
  final Widget logo;
  final String currency;
  final bool dark;
}

/// Karats on the screen, the most traded one larger.
const boardKarats = [24, 22, 21, 18];
const _main = 21;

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
    final bg = dark ? const Color(0xFF1C120D) : c.bg, card = dark ? const Color(0xFF2A1C15) : c.card, line = dark ? const Color(0xFF4A372B) : c.line;
    final text = dark ? const Color(0xFFF6EBD8) : c.value, soft = dark ? const Color(0xFFC0AE9B) : c.label, gold = dark ? const Color(0xFFE9C579) : c.primary;
    return LayoutBuilder(
      builder: (context, box) {
        final tall = box.maxHeight > box.maxWidth;
        final u = box.maxWidth / (tall ? 1080 : 1920);
        TextStyle st(double size, Color color, {FontWeight w = FontWeight.w700}) => TextStyle(fontFamily: AppFonts.body, fontSize: size * u, height: 1.25, color: color, fontWeight: w);
        final two = boardKarats.any((k) => data.gold[k] != null && data.gold[k]!.$1 != data.gold[k]!.$2);
        final now = DateTime.now();
        Widget price(String? label, double v, double size) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (label != null) Text(label, style: st(26, soft, w: FontWeight.w400)),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(f2(v), style: st(size, text).copyWith(fontFamily: AppFonts.numbers)),
                SizedBox(width: 14 * u),
                Text(data.currency, style: st(34, soft, w: FontWeight.w400)),
              ],
            ),
          ],
        );
        Widget row(int k) {
          final p = data.gold[k], main = k == _main;
          final size = (main ? 104.0 : 76.0) * (two && tall ? .62 : 1);
          return Expanded(
            flex: main ? 13 : 10,
            child: Container(
              margin: EdgeInsets.only(bottom: 22 * u),
              padding: EdgeInsets.symmetric(horizontal: 56 * u),
              decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(34 * u), border: Border.all(color: main ? gold : line, width: (main ? 3 : 1.5) * u)),
              child: Row(
                children: [
                  Expanded(child: Text(tr('عيار {0}', [k]), style: st(main ? 68 : 54, gold))),
                  if (p == null)
                    Text('—', style: st(size, soft))
                  else if (two) ...[
                    price(tr('شراء'), p.$1, size),
                    SizedBox(width: (tall ? 40 : 110) * u),
                    price(tr('بيع'), p.$2, size),
                  ] else
                    price(null, p.$2, size),
                ],
              ),
            ),
          );
        }

        return Material(
          color: bg,
          child: Padding(
            padding: EdgeInsets.fromLTRB(70 * u, 44 * u, 70 * u, 30 * u),
            child: Column(
              children: [
                SizedBox(
                  height: 190 * u,
                  child: Row(
                    children: [
                      SizedBox(
                        height: 170 * u,
                        child: FittedBox(
                          child: dark ? ColorFiltered(colorFilter: const ColorFilter.mode(Color(0xFFE9C579), BlendMode.srcIn), child: data.logo) : data.logo,
                        ),
                      ),
                      const Spacer(),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(hmOf(now), style: st(84, text).copyWith(fontFamily: AppFonts.numbers)),
                          Text(ymdOf(now), style: st(34, soft, w: FontWeight.w400).copyWith(fontFamily: AppFonts.numbers)),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 30 * u),
                for (final k in boardKarats) row(k),
                Row(
                  children: [
                    Expanded(child: Text(tr('سعر الجرام دون المصنعية'), style: st(28, soft, w: FontWeight.w400))),
                    if (data.at != null) Text(tr('آخر تحديث {0}', [hmOf(data.at!.toLocal())]), style: st(28, soft, w: FontWeight.w400)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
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
    void save(ShowLink l) => ref.read(dataBackendProvider).diamond?.saveLink(l);
    Widget screen() => priceBoard(design: link.design, BoardData(
      gold: {for (final k in boardKarats) if (ps?.gold[k] case final p?) k: (LocalCur.value(p.usdBuy), LocalCur.value(p.usdSell))},
      at: ps?.goldUpdatedAt,
      logo: GoldLogo(width: 150, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
      currency: LocalCur.sym,
      dark: link.dark,
    ));
    return DiamondPage(
      title: tr('شاشة الأسعار (مبدئي)'),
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
