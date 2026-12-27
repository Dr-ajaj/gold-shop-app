import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/diamond/diamond_page.dart';
import 'package:gold_shop_app/features/diamond/piece_choice.dart';
import 'package:gold_shop_app/features/export/export_assets.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'piece_labels.dart';

/// «طباعة الملصقات»: a label for each chosen piece.
class StickersPage extends ConsumerStatefulWidget {
  const StickersPage({super.key, this.first = const []});

  /// Pieces chosen on opening.
  final List<String> first;

  @override
  ConsumerState<StickersPage> createState() => _StickersPageState();
}

class _StickersPageState extends ConsumerState<StickersPage> {
  late List<String> _chosen = widget.first;
  LabelSize _size = LabelSize.roll;
  bool _busy = false;

  Future<void> _print(List<ShopPiece> pieces) async {
    setState(() => _busy = true);
    try {
      final shop = ref.read(shopConfigProvider);
      final bytes = await labelsPdf(pieces, _size, shopName: shop.nameAr, qr: ref.read(featureOpenProvider(Features.pieceQr)), assets: await ExportAssets.load(shop));
      await Printing.layoutPdf(name: tr('ملصقات القطع'), onLayout: (_) async => bytes);
    } catch (_) {
      if (mounted) showToast(context, tr('تعذّرت الطباعة. حاول مجدداً.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[];
    final chosen = [for (final id in _chosen) ...all.where((p) => p.id == id)];
    final sample = chosen.firstOrNull ?? all.firstOrNull;
    return DiamondPage(
      title: tr('طباعة الملصقات'),
      back: tr('المعروضات'),
      start: [
        Seg<LabelSize>(options: [for (final s in LabelSize.values) (s, s.labelAr)], value: _size, onChanged: (s) => setState(() => _size = s)),
        const SizedBox(height: 12),
        if (sample != null)
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('شكل الملصق')),
                LabelSample(piece: sample, size: _size, shopName: ref.watch(shopConfigProvider).nameAr, qr: ref.watch(featureOpenProvider(Features.pieceQr))),
              ],
            ),
          ),
        PillButton(
          chosen.isEmpty ? tr('اختر القطع للطباعة') : tr('طباعة الملصقات: {0}', [chosen.length]),
          key: const ValueKey('printLabels'),
          block: true,
          onPressed: chosen.isEmpty || _busy ? null : () => _print(chosen),
        ),
        const SizedBox(height: 16),
      ],
      end: [PieceChoice(chosen: _chosen, onChanged: (v) => setState(() => _chosen = v))],
    );
  }
}

/// A label as it will be printed, in its own proportions: always black on white.
class LabelSample extends StatelessWidget {
  const LabelSample({super.key, required this.piece, required this.size, required this.shopName, required this.qr});
  final ShopPiece piece;
  final LabelSize size;
  final String shopName;
  final bool qr;

  @override
  Widget build(BuildContext context) {
    final p = piece;
    // 1 unit = 1 mm; FittedBox makes it as large as the card allows.
    Widget t(String s, double h, {bool b = false}) =>
        Text(s, maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(fontFamily: AppFonts.body, fontSize: h, height: 1.25, color: Colors.black, fontWeight: b ? FontWeight.w700 : FontWeight.w400));
    Widget code(double side) => qr
        ? QrImageView(data: labelCode(p), size: side, padding: EdgeInsets.zero, errorCorrectionLevel: QrErrorCorrectLevel.M)
        : SizedBox(width: side * 1.5, height: side, child: const CustomPaint(painter: _Bars()));
    final facts = tr('عيار {0} · {1} جم', [p.karat, f2(p.weight)]);
    final tail = size == LabelSize.tail;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: context.shop.soft, borderRadius: BorderRadius.circular(12)),
      child: FittedBox(
        child: SizedBox(
          width: size.width,
          height: tail ? size.height : size.height,
          child: tail
              ? Row(
                  children: [
                    _paper(SizedBox(width: 22, height: 11, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1.2), child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [t(facts, 2, b: true), t(p.name, 1.9), t('${p.number}', 1.9)])))),
                    const SizedBox(width: .3),
                    _paper(SizedBox(width: 21.7, height: 11, child: Center(child: code(8.6)))),
                    _paper(const SizedBox(width: 28, height: 3)),
                  ],
                )
              : _paper(
                  Padding(
                    padding: const EdgeInsets.all(2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [t(shopName, 2.3), const SizedBox(height: .8), t(p.name, 3, b: true), const SizedBox(height: .7), t(facts, 2.6), const SizedBox(height: .3), t(tr('رقم {0}', [p.number]), 2.3)],
                          ),
                        ),
                        const SizedBox(width: 2),
                        code(qr ? 19 : 12),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _paper(Widget child) => DecoratedBox(decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(1)), child: child);
}

/// Stands for a Code 128 in the sample; the print has the real one.
class _Bars extends CustomPainter {
  const _Bars();

  @override
  void paint(Canvas canvas, Size size) {
    const widths = [2, 1, 1, 2, 3, 1, 1, 3, 2, 1, 2, 2, 1, 1, 3, 1, 2, 3, 1, 2, 1, 2, 2, 1, 3, 1, 1, 2, 1, 3];
    final unit = size.width / widths.fold(0, (a, b) => a + b);
    var x = 0.0;
    for (final (i, w) in widths.indexed) {
      if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, 0, w * unit, size.height), Paint()..color = Colors.black);
      x += w * unit;
    }
  }

  @override
  bool shouldRepaint(_Bars old) => false;
}

/// The piece's code on the screen, large enough for any phone's camera.
Future<void> showPieceQr(BuildContext context, ShopPiece piece) => showShopSheet<void>(
  context,
  (ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(piece.name),
      Center(
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
          child: QrImageView(data: labelCode(piece), size: 210, padding: EdgeInsets.zero, errorCorrectionLevel: QrErrorCorrectLevel.M),
        ),
      ),
      const SizedBox(height: 12),
      Text(tr('عيار {0} · {1} جم · رقم {2}', [piece.karat, f2(piece.weight), piece.number]), textAlign: TextAlign.center, style: TextStyle(color: ctx.shop.label)),
      const SizedBox(height: 16),
      Consumer(
        builder: (ctx, ref, _) => ref.watch(featureOpenProvider(Features.stickers))
            ? PillButton(
                tr('طباعة ملصق القطعة'),
                block: true,
                onPressed: () {
                  final nav = Navigator.of(ctx);
                  nav.pop();
                  nav.push(MaterialPageRoute<void>(builder: (_) => StickersPage(first: [piece.id])));
                },
              )
            : const SizedBox.shrink(),
      ),
    ],
  ),
);
