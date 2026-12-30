/// «اسم / وصف القطعة» of the sale form with «المعروضات»: a + button that
/// opens the pieces, and suggestions that slide under the field while typing.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';

import 'piece_code.dart';
import 'piece_form.dart';
import 'piece_logic.dart';
import 'piece_scan.dart';
import 'piece_widgets.dart';

class PieceNameField extends ConsumerWidget {
  const PieceNameField({super.key, required this.controller, required this.selected, required this.taken, required this.onPick, required this.onClear, required this.onTag});
  final TextEditingController controller;

  /// Details written on the tag of a piece that is not on display.
  final ValueChanged<TagData> onTag;

  /// Piece the form is filled from (null = typed by hand).
  final ShopPiece? selected;

  /// Pieces already in this sale's basket: not offered again.
  final Set<String> taken;
  final ValueChanged<ShopPiece> onPick;
  final VoidCallback onClear;

  Future<void> _open(BuildContext context) async {
    final p = await showAppSheet<ShopPiece>(context, title: tr('اختيار قطعة من المعروضات'), builder: (_) => _PiecePicker(taken: taken));
    if (p != null && context.mounted) onPick(p);
  }

  void _use(BuildContext context, WidgetRef ref, String raw) => useCodeInSale(context, ref, raw, taken: taken, onPick: onPick, onTag: onTag);

  Future<void> _read(BuildContext context, WidgetRef ref) async {
    final raw = await readCode(context);
    if (raw != null && context.mounted) _use(context, ref, raw);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codes = ref.watch(pieceCodeOpenProvider);
    final body = _body(context, ref, codes);
    return codes ? ReaderListener(onCode: (raw) => _use(context, ref, raw), child: body) : body;
  }

  Widget _body(BuildContext context, WidgetRef ref, bool codes) {
    final c = context.shop;
    final all = [
      for (final p in ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[])
        if (!taken.contains(p.id)) p,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: AppInput(key: const ValueKey('saleNote'), controller: controller, hint: codes ? tr('اكتب الاسم أو اختر قطعة') : tr('اكتب الاسم أو اختر من المعروضات'), semanticsLabel: tr('اسم أو وصف القطعة'))),
            if (codes) ...[
              const SizedBox(width: 8),
              CodeButton(key: const ValueKey('saleReadCode'), onPressed: () => _read(context, ref)),
            ],
            const SizedBox(width: 8),
            Tooltip(
              message: tr('اختيار قطعة من المعروضات'),
              child: SizedBox.square(
                dimension: 48,
                child: IconButton(
                  key: const ValueKey('salePickPiece'),
                  onPressed: () => _open(context),
                  style: IconButton.styleFrom(backgroundColor: c.primary, foregroundColor: c.onPrimary, shape: const CircleBorder()),
                  icon: const Icon(Icons.add_rounded, size: 26),
                ),
              ),
            ),
          ],
        ),
        if (selected != null)
          _Selected(piece: selected!, onClear: onClear)
        else
          ValueListenableBuilder(
            valueListenable: controller,
            builder: (_, v, _) {
              final hits = v.text.trim().isEmpty ? const <ShopPiece>[] : matchPieces(all, v.text);
              if (hits.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 76,
                  child: ListView.separated(
                    key: const ValueKey('pieceSuggestions'),
                    scrollDirection: Axis.horizontal,
                    itemCount: hits.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => _Suggestion(hits[i], onTap: () => onPick(hits[i])),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _Suggestion extends ConsumerWidget {
  const _Suggestion(this.piece, {required this.onTap});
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
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.line, width: .5),
      ),
      child: InkWell(
        key: ValueKey('suggest_${piece.id}'),
        onTap: onTap,
        child: SizedBox(
          width: 208,
          child: Row(
            children: [
              SizedBox(width: 70, height: 76, child: PiecePicture(piece)),
              const SizedBox(width: 8),
              Expanded(child: _PieceLines(piece, price)),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }
}

class _PieceLines extends StatelessWidget {
  const _PieceLines(this.piece, this.price);
  final ShopPiece piece;
  final double? price;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(piece.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.35, fontWeight: FontWeight.w700, color: c.text)),
        Text(tr('عيار {0} · {1} جم', [piece.karat, f2(piece.weight)]), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.35, color: c.label)),
        LiraText(price == null ? '—' : DispCur.money(price), maxLines: 1, overflow: TextOverflow.ellipsis, style: numberStyle(c, size: 13).copyWith(height: 1.35)),
      ],
    );
  }
}

/// The chosen piece under the field; × keeps the filled values but unlinks it.
class _Selected extends ConsumerWidget {
  const _Selected({required this.piece, required this.onClear});
  final ShopPiece piece;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    return Container(
      key: const ValueKey('selectedPiece'),
      margin: const EdgeInsets.only(top: 8),
      height: 76,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          SizedBox(width: 76, height: 76, child: PiecePicture(piece)),
          const SizedBox(width: 10),
          Expanded(child: _PieceLines(piece, ref.watch(piecePriceProvider(piece)))),
          IconButton(onPressed: onClear, icon: const Icon(Icons.close, size: 18), tooltip: tr('إلغاء ربط القطعة')),
        ],
      ),
    );
  }
}

/// Sheet of the + button: add, search, kinds, cards.
class _PiecePicker extends ConsumerStatefulWidget {
  const _PiecePicker({required this.taken});
  final Set<String> taken;

  @override
  ConsumerState<_PiecePicker> createState() => _PiecePickerState();
}

class _PiecePickerState extends ConsumerState<_PiecePicker> {
  final _q = TextEditingController();
  PieceCategory? _category;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _addNew() async {
    final p = await showPieceForm(context);
    if (p != null && mounted) Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    final all = [
      for (final p in ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[])
        if (!widget.taken.contains(p.id)) p,
    ];
    final hits = matchPieces(all, _q.text, category: _category);
    final canAdd = ref.watch(currentRoleProvider)?.canEditStock ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppInput(key: const ValueKey('pieceSearch'), controller: _q, hint: tr('ابحث بالاسم أو الرقم أو الوزن'), semanticsLabel: tr('بحث في المعروضات'), onChanged: (_) => setState(() {})),
        const SizedBox(height: 10),
        CategoryChips(pieces: all, value: _category, onChanged: (k) => setState(() => _category = k)),
        const SizedBox(height: 12),
        if (hits.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(tr('لا توجد قطعة مطابقة للبحث'), textAlign: TextAlign.center, style: TextStyle(color: context.shop.label)),
          )
        else
          PieceGrid(pieces: hits, onTap: (p) => Navigator.of(context).pop(p)),
        if (canAdd) ...[
          const SizedBox(height: 14),
          PillButton(label: tr('+ إضافة قطعة جديدة'), kind: BtnKind.ghost, onPressed: _addNew),
        ],
      ],
    );
  }
}
