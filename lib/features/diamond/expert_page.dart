import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/numbers.dart' show StatCard, StatGrid;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/pieces/piece_form.dart';
import 'package:gold_shop_app/features/pieces/piece_widgets.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart' hide StatTile;
import 'package:material_ui/material_ui.dart';

import 'diamond_logic.dart';
import 'diamond_page.dart';

/// «عين الخبير»: pieces that have been in the window for long, and the money
/// standing still in them.
class ExpertPage extends ConsumerStatefulWidget {
  const ExpertPage({super.key});

  @override
  ConsumerState<ExpertPage> createState() => _ExpertPageState();
}

class _ExpertPageState extends ConsumerState<ExpertPage> {
  int _days = 90;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final stale = stalePieces(ref.watch(availablePiecesProvider).value ?? const [], ref.watch(clockProvider).now(), _days);
    double usd(ShopPiece p) => ref.watch(piecePriceProvider(p)) ?? 0;
    final total = stale.fold<double>(0, (a, x) => a + usd(x.piece));
    final byKind = <PieceCategory, double>{};
    for (final x in stale) {
      byKind[x.piece.category] = (byKind[x.piece.category] ?? 0) + usd(x.piece);
    }
    final kinds = byKind.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return DiamondPage(
      title: tr('عين الخبير'),
      start: [
        Seg<int>(
          options: [for (final d in const [30, 60, 90, 180]) (d, tr('{0} يوماً', [d]))],
          value: _days,
          onChanged: (v) => setState(() => _days = v),
        ),
        const SizedBox(height: 12),
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('رأس مال متوقف في الواجهة'), style: TextStyle(fontSize: 13, color: c.label)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(wholeMoneySym(total), key: const ValueKey('staleTotal'), style: numberStyle(c, size: 34).copyWith(color: c.value)),
              ),
              const SizedBox(height: 12),
              StatGrid(
                children: [
                  StatCard(label: tr('القطع الراكدة'), value: fCount(stale.length)),
                  StatCard(label: tr('وزنها'), value: f2(stale.fold<double>(0, (a, x) => a + x.piece.weight)), unit: tr('جم')),
                ],
              ),
            ],
          ),
        ),
        if (kinds.isNotEmpty)
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('حسب الصنف')),
                for (final k in kinds)
                  NameBar(name: k.key.labelAr, value: wholeMoneySym(k.value), fraction: NumMask.on ? 0 : k.value / (kinds.first.value > 0 ? kinds.first.value : 1)),
              ],
            ),
          ),
      ],
      end: [
        if (stale.isEmpty)
          ShopCard(child: Center(child: Text(tr('لا توجد قطع راكدة'), style: TextStyle(color: c.label))))
        else
          ListCard(
            children: [
              for (final x in stale)
                ListRow(
                  key: ValueKey('stale_${x.piece.id}'),
                  leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 52, height: 52, child: PiecePicture(x.piece))),
                  title: x.piece.name,
                  subtitle: tr('عيار {0} · {1} جم · رقم {2}', [x.piece.karat, f2(x.piece.weight), x.piece.number]),
                  trailing: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(tr('{0} يوماً', [x.days]), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: x.days >= 180 ? c.danger : c.value)),
                      Text(wholeMoneySym(usd(x.piece)), style: TextStyle(fontSize: 12, color: c.label)),
                    ],
                  ),
                  chevron: false,
                  onTap: () => showPieceForm(context, piece: x.piece),
                ),
            ],
          ),
      ],
    );
  }
}
