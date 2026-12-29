import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_logic.dart';
import 'package:gold_shop_app/features/pieces/piece_widgets.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart' show gx;

/// Chooses pieces on display: kinds, «select all», then a list with a tick.
class PieceChoice extends ConsumerStatefulWidget {
  const PieceChoice({super.key, required this.chosen, required this.onChanged});

  /// Piece ids, in the order they were chosen.
  final List<String> chosen;
  final ValueChanged<List<String>> onChanged;

  @override
  ConsumerState<PieceChoice> createState() => _PieceChoiceState();
}

class _PieceChoiceState extends ConsumerState<PieceChoice> {
  PieceCategory? _kind;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[];
    final shown = matchPieces(all, '', category: _kind);
    final chosen = widget.chosen, every = shown.isNotEmpty && shown.every((p) => chosen.contains(p.id));
    if (all.isEmpty) return ShopCard(child: Center(child: Text(tr('لا توجد قطع معروضة بعد'), style: TextStyle(color: c.label))));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CategoryChips(pieces: all, value: _kind, onChanged: (k) => setState(() => _kind = k)),
        SizedBox(
          height: 44,
          child: Row(
            children: [
              const SizedBox(width: 4),
              Expanded(child: Text(tr('اخترت {0} من {1}', [chosen.length, all.length]), style: TextStyle(fontSize: 13, color: c.label))),
              TextButton(
                key: const ValueKey('chooseAll'),
                onPressed: () {
                  final ids = {for (final p in shown) p.id};
                  widget.onChanged(every ? [for (final x in chosen) if (!ids.contains(x)) x] : [...chosen, ...ids.where((x) => !chosen.contains(x))]);
                },
                child: Text(every ? tr('إلغاء الكل') : tr('تحديد الكل'), style: TextStyle(color: c.primaryPress, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
        ListCard(
          children: [
            for (final p in shown)
              ListRow(
                key: ValueKey('choose_${p.id}'),
                leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 48, height: 48, child: PiecePicture(p))),
                title: p.name,
                subtitle: gx('عيار {0} · {1} جم · رقم {2}', [p.karat, f2(p.weight), p.number]),
                chevron: false,
                trailing: Icon(chosen.contains(p.id) ? Icons.check_circle : Icons.circle_outlined, color: chosen.contains(p.id) ? c.primary : c.line, size: 26),
                onTap: () => widget.onChanged(chosen.contains(p.id) ? [for (final x in chosen) if (x != p.id) x] : [...chosen, p.id]),
              ),
          ],
        ),
      ],
    );
  }
}
