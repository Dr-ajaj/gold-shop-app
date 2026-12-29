import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_widgets.dart';
import 'package:gold_shop_app/features/settings/data/update_service.dart' show downloadPageUrl;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart';
import 'piece_choice.dart';
import 'show_app.dart' show KeepAwake;
import 'show_view.dart';
import 'shop_currency.dart';

/// A link page's prices (v200): in the Syrian market of the Saudi base, the
/// lira at the day's dollar, as the server prices them; else the shop's own.
bool get _liraLink => HomeShop.saudi && AppMarket.current == Market.syria && DispCur.cur == DisplayCurrency.syp && DispCur.rate > 0;
String _showMoney(double usd) => !_liraLink || NumMask.on
    ? wholeMoney(usd)
    : (usd * DispCur.rate).round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

/// The currency beside [showItems]' prices.
String get showSym => _liraLink ? tr('ل.س') : LocalCur.sym;

/// Pieces [ids] still on display, as a customer sees them.
List<ShowItem> showItems(WidgetRef ref, List<String> ids) {
  final all = {for (final p in ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[]) p.id: p};
  return [
    for (final id in ids)
      if (all[id] case final p?)
        ShowItem(name: p.name, karat: p.karat, weight: p.weight, price: switch (ref.watch(piecePriceProvider(p))) { null => null, final usd => _showMoney(usd) }, picture: PiecePicture(p)),
  ];
}

/// The link's address: this shop's app on the web ([ShowApp] answers it).
String showUrl(String shopId, ShowLink l) => '${downloadPageUrl(shopId)}app/#/${l.kind.name}/${l.token}';

/// «المعرض الحي»: which pieces the shop's screen shows, and for how long.
class ShowcasePage extends ConsumerWidget {
  const ShowcasePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final shop = ref.watch(shopConfigProvider);
    final link = (ref.watch(showLinksProvider).value ?? const <ShowLink>[]).where((l) => l.kind == ShowKind.tv).firstOrNull ?? ShowLink(id: newId(), kind: ShowKind.tv, token: ShowLink.newToken(ShowKind.tv));
    void save(ShowLink l) {
      ref.read(dataBackendProvider).diamond?.saveLink(l);
      keepShopCurrency(ref);
    }
    final items = showItems(ref, link.pieces);
    Widget screen() => ShowScreen(
      items: items,
      seconds: link.seconds,
      currency: showSym,
      logo: GoldLogo(width: 150, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
    );
    return DiamondPage(
      title: tr('المعرض الحي'),
      start: [
        if (items.isEmpty)
          ShopCard(child: Center(child: Text(tr('اختر القطع التي تظهر على الشاشة'), style: TextStyle(color: c.label))))
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: AspectRatio(aspectRatio: 16 / 9, child: KeepAwake(child: screen()))),
          ),
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('مدة كل قطعة'), style: TextStyle(fontSize: 13, color: c.label)),
              const SizedBox(height: 8),
              Seg<int>(options: [for (final s in const [6, 10, 15, 30]) (s, tr('{0} ث', [s]))], value: link.seconds, onChanged: (s) => save(link.copyWith(seconds: s))),
            ],
          ),
        ),
        if (items.isNotEmpty) ...[
          PillButton(
            tr('العرض على هذا الجهاز'),
            block: true,
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(fullscreenDialog: true, builder: (ctx) => GestureDetector(onTap: () => Navigator.of(ctx).pop(), child: KeepAwake(child: screen()))),
            ),
          ),
          const SizedBox(height: 10),
          if (link.token.isNotEmpty) LinkRow(title: tr('رابط شاشة المحل'), url: showUrl(shop.shopId, link)),
          const SizedBox(height: 16),
        ],
      ],
      end: [PieceChoice(chosen: link.pieces, onChanged: (v) => save(link.copyWith(pieces: v)))],
    );
  }
}

/// A link with a copy button.
class LinkRow extends StatelessWidget {
  const LinkRow({super.key, required this.title, required this.url});
  final String title, url;

  @override
  Widget build(BuildContext context) => ListCard(
    children: [
      ListRow(
        leading: const IconBox(Icons.link_rounded, soft: true),
        title: title,
        subtitle: url.replaceFirst(RegExp('^https?://'), ''),
        subtitleLtr: true,
        chevron: false,
        trailing: PillButton(
          tr('نسخ'),
          kind: BtnKind.ghost,
          size: BtnSize.xs,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) showToast(context, tr('نُسخ الرابط'));
          },
        ),
      ),
    ],
  );
}
