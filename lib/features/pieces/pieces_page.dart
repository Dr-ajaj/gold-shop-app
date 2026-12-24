import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart' show SubPage;
import 'package:material_ui/material_ui.dart';

import 'piece_form.dart';
import 'piece_logic.dart';
import 'piece_widgets.dart';

/// «المعروضات»: every piece in the shop as a card (photo, name, weight, price).
class PiecesPage extends ConsumerStatefulWidget {
  const PiecesPage({super.key});

  @override
  ConsumerState<PiecesPage> createState() => _PiecesPageState();
}

class _PiecesPageState extends ConsumerState<PiecesPage> {
  final _q = TextEditingController();
  PieceCategory? _category;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _add() {
    final full = ref.read(piecesRepoProvider)?.addBlocked;
    full == null ? showPieceForm(context) : showToast(context, full);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final all = ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[];
    final hits = matchPieces(all, _q.text, category: _category);
    final canEdit = ref.watch(currentRoleProvider)?.canEditStock ?? false;
    final grams = hits.fold<double>(0, (a, p) => a + p.weight);
    return SubPage(
      title: 'المعروضات',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canEdit) ...[
            PillButton(key: const ValueKey('pieceAdd'), label: '+ إضافة قطعة جديدة', onPressed: _add),
            const SizedBox(height: 12),
          ],
          AppInput(controller: _q, hint: 'ابحث بالاسم أو الرقم أو الوزن', semanticsLabel: 'بحث في المعروضات', onChanged: (_) => setState(() {})),
          const SizedBox(height: 10),
          CategoryChips(pieces: all, value: _category, onChanged: (k) => setState(() => _category = k)),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 10),
            child: SmallText('عدد القطع: ${hits.length} · مجموع الوزن: ${f2(grams)} جم'),
          ),
          if (hits.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(all.isEmpty ? 'لا توجد قطع معروضة بعد' : 'لا توجد قطعة مطابقة للبحث', textAlign: TextAlign.center, style: TextStyle(color: c.label)),
            )
          else
            PieceGrid(
              pieces: hits,
              onTap: (p) {
                if (canEdit) showPieceForm(context, piece: p);
              },
            ),
        ],
      ),
    );
  }
}
