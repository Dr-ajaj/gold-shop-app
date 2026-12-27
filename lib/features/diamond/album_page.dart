import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/gold_logo.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_logic.dart' show waPhone;
import 'package:gold_shop_app/features/pieces/piece_widgets.dart';
import 'package:gold_shop_app/features/settings/domain/dates.dart' show ymdOf;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'customer_field.dart';
import 'diamond_page.dart';
import 'piece_choice.dart';
import 'show_view.dart';
import 'showcase_page.dart' show LinkRow, showItems, showUrl;

/// «الألبوم الخاص»: links with pieces chosen for one customer.
class AlbumPage extends ConsumerWidget {
  const AlbumPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final people = {for (final x in ref.watch(shopCustomersProvider).value ?? const <Customer>[]) x.id: x};
    final pieces = {for (final p in ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[]) p.id: p};
    final albums = [for (final l in ref.watch(showLinksProvider).value ?? const <ShowLink>[]) if (l.album) l]..sort((a, b) => (b.createdAt ?? DateTime(9999)).compareTo(a.createdAt ?? DateTime(9999)));
    void open(ShowLink? l) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AlbumEditPage(link: l)));
    return DiamondPage(
      title: tr('الألبوم الخاص'),
      start: [
        PillButton(tr('ألبوم جديد'), key: const ValueKey('albumNew'), block: true, onPressed: () => open(null)),
        const SizedBox(height: 16),
        if (albums.isEmpty) ShopCard(child: Center(child: Text(tr('لا توجد ألبومات بعد'), style: TextStyle(color: c.label)))),
        for (final l in albums)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ShopCard(
              padding: EdgeInsets.zero,
              child: InkWell(
                key: ValueKey('album_${l.id}'),
                onTap: () => open(l),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(people[l.customerId]?.name ?? '—', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.value)),
                                Text('${tr('عدد القطع: {0}', [l.pieces.where(pieces.containsKey).length])}${l.createdAt == null ? '' : ' · ${ymdOf(l.createdAt!.toLocal())}'}', style: TextStyle(fontSize: 12, color: c.label)),
                              ],
                            ),
                          ),
                          if ((people[l.customerId]?.phone ?? '').isNotEmpty) PillButton(tr('واتساب'), kind: BtnKind.wa, size: BtnSize.xs, onPressed: () => sendAlbum(ref, l, people[l.customerId]!)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final p in l.pieces.map((id) => pieces[id]).nonNulls.take(5))
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 54, height: 54, child: PiecePicture(p))),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Future<void> sendAlbum(WidgetRef ref, ShowLink l, Customer who) async {
  final text = Terms.inArabic(() => tr('أهلاً {0}، اخترنا لك هذه القطع من {1}:', [who.name, ref.read(shopConfigProvider).nameAr]));
  await launchUrl(Uri.parse('https://wa.me/${waPhone(who.phone)}?text=${Uri.encodeComponent('$text\n${showUrl(ref.read(shopConfigProvider).shopId, l)}')}'), mode: LaunchMode.externalApplication);
}

/// One album: whose it is, its pieces, and how the customer sees it.
class AlbumEditPage extends ConsumerStatefulWidget {
  const AlbumEditPage({super.key, this.link});
  final ShowLink? link;

  @override
  ConsumerState<AlbumEditPage> createState() => _AlbumEditPageState();
}

class _AlbumEditPageState extends ConsumerState<AlbumEditPage> {
  late String? _who = widget.link?.customerId;
  late List<String> _pieces = widget.link?.pieces ?? const [];

  Future<void> _save() async {
    if (_who == null) return showToast(context, tr('اختر العميل'));
    if (_pieces.isEmpty) return showToast(context, tr('اختر قطعة واحدة على الأقل'));
    final old = widget.link;
    try {
      await ref.read(dataBackendProvider).diamond?.saveLink(ShowLink(id: old?.id ?? newId(), kind: ShowKind.album, token: old?.token ?? ShowLink.newToken(ShowKind.album), customerId: _who, pieces: _pieces, createdAt: old?.createdAt));
      if (mounted) Navigator.of(context).pop();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = ref.watch(shopConfigProvider);
    final who = (ref.watch(shopCustomersProvider).value ?? const <Customer>[]).where((x) => x.id == _who).firstOrNull;
    final link = widget.link;
    return DiamondPage(
      title: link == null ? tr('ألبوم جديد') : tr('الألبوم الخاص'),
      back: tr('رجوع'),
      start: [
        CustomerField(chosen: _who, onChanged: (x) => setState(() => _who = x?.id)),
        if (link != null && link.token.isNotEmpty) ...[LinkRow(title: tr('رابط الألبوم'), url: showUrl(shop.shopId, link)), const SizedBox(height: 12)],
        PillButton(
          tr('كما يراه العميل'),
          key: const ValueKey('albumLook'),
          kind: BtnKind.ghost,
          block: true,
          onPressed: _pieces.isEmpty
              ? null
              : () => Navigator.of(context, rootNavigator: true).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (ctx) => Scaffold(
                      body: Consumer(
                        builder: (ctx, ref, _) => AlbumView(
                          items: showItems(ref, _pieces),
                          logo: GoldLogo(width: 150, maskAsset: shop.logoMaskAsset, semanticLabel: shop.nameAr),
                          shopName: shop.nameAr,
                          customer: who?.name ?? '',
                          currency: LocalCur.sym,
                        ),
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 10),
        PillButton(tr('حفظ'), block: true, onPressed: _save),
        if (link != null) ...[
          const SizedBox(height: 10),
          PillButton(
            tr('حذف الألبوم'),
            kind: BtnKind.danger,
            block: true,
            onPressed: () async {
              if (!await confirmDialog(context, title: tr('حذف الألبوم'), message: tr('لن يفتح الرابط بعد ذلك.'), confirmLabel: tr('حذف'), danger: true)) return;
              await ref.read(dataBackendProvider).diamond?.deleteLink(link.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
        const SizedBox(height: 16),
      ],
      end: [PieceChoice(chosen: _pieces, onChanged: (v) => setState(() => _pieces = v))],
    );
  }
}
