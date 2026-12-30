/// Building blocks of «المعروضات»: picture, card, grid and kind filter.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';

import 'piece_art.dart';
import 'piece_logic.dart';

/// Price of each piece now, USD (null = gold price unknown).
final piecePriceProvider = Provider.autoDispose.family<double?, ShopPiece>((ref, p) {
  final pick = ref.watch(shopSettingsProvider.select((s) => s.value?.pricePick)) ?? Side.sell;
  return pieceTotalUsd(p, ref.watch(pricesStateProvider).value, pick);
});

/// The piece's photo, or the drawing of its kind.
class PiecePicture extends ConsumerWidget {
  const PiecePicture(this.piece, {super.key});
  final ShopPiece piece;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = piece.photoPath;
    final photo = piece.photo ?? (path == null ? null : ref.watch(piecePhotoProvider(path)).value);
    return ColoredBox(
    color: context.shop.soft,
    child: photo == null
        ? Padding(padding: const EdgeInsets.all(6), child: PieceArt(piece.category))
        : Image.memory(photo, fit: BoxFit.cover, width: double.infinity, height: double.infinity, cacheWidth: 600, gaplessPlayback: true),
    );
  }
}

/// Card of one piece: picture, name, karat · weight, price now.
class PieceCard extends ConsumerWidget {
  const PieceCard(this.piece, {super.key, required this.onTap});
  final ShopPiece piece;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final price = ref.watch(piecePriceProvider(piece));
    return Material(
      color: c.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.line, width: .5),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(aspectRatio: 1.25, child: PiecePicture(piece)),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(piece.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text)),
                  Text(tr('عيار {0} · {1} جم', [piece.karat, f2(piece.weight)]), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.label)),
                  const SizedBox(height: 2),
                  LiraText(price == null ? '—' : DispCur.money(price), maxLines: 1, overflow: TextOverflow.ellipsis, style: numberStyle(c, size: 14)),
                  Text(tr('رقم {0}', [piece.number]), style: TextStyle(fontSize: 11, color: c.label)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cards in rows of 2 (phone) or 3 (wide).
class PieceGrid extends StatelessWidget {
  const PieceGrid({super.key, required this.pieces, required this.onTap});
  final List<ShopPiece> pieces;
  final ValueChanged<ShopPiece> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 10.0;
      final cols = box.maxWidth >= 480 ? 3 : 2;
      final w = ((box.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final p in pieces) SizedBox(key: ValueKey('piece_${p.id}'), width: w, child: PieceCard(p, onTap: () => onTap(p))),
        ],
      );
    },
  );
}

/// «الكل» + the kinds present in [pieces].
class CategoryChips extends StatelessWidget {
  const CategoryChips({super.key, required this.pieces, required this.value, required this.onChanged});
  final List<ShopPiece> pieces;
  final PieceCategory? value;
  final ValueChanged<PieceCategory?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final present = {for (final p in pieces) p.category};
    Widget chip(PieceCategory? k, String label) {
      final on = k == value;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: TextButton(
          onPressed: () => onChanged(k),
          style: TextButton.styleFrom(
            backgroundColor: on ? c.primary : c.card,
            foregroundColor: on ? c.onPrimary : c.value,
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: StadiumBorder(side: BorderSide(color: on ? c.primary : c.line, width: .5)),
            textStyle: const TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w700, fontSize: 13),
          ),
          child: Text(label),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          chip(null, tr('الكل')),
          for (final k in PieceCategory.values)
            if (present.contains(k) || k == value) chip(k, k.labelAr),
        ],
      ),
    );
  }
}
