import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'branch_widgets.dart';

/// «نقل بضاعة»: the sender sends, the receiving branch confirms.
class TransferPage extends ConsumerStatefulWidget {
  const TransferPage({super.key});

  @override
  ConsumerState<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends ConsumerState<TransferPage> {
  String? _from, _to;
  bool _byPiece = true;
  int _karat = 21;
  final _picked = <String>{};
  final _grams = TextEditingController();

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  String _g(double v) => tr('{0} جم', [f2(v)]);

  /// Side by side while they fit, a list otherwise.
  Widget _branch(Map<String, String> names, List<String> ids, String value, ValueChanged<String> onChanged) => ids.length <= 3
      ? Seg<String>(options: [for (final k in ids) (k, names[k]!)], value: value, onChanged: onChanged)
      : PillButton(names[value]!, kind: BtnKind.ghost, block: true, onPressed: () async {
          final v = await pickBranch(context, tr('الفرع'), {for (final k in ids) k: names[k]!});
          if (v != null) onChanged(v);
        });

  void _send(BranchStore s, String from, String to) {
    try {
      s.send(from: from, to: to, pieceIds: _byPiece ? _picked.toList() : const [], karat: _karat, grams: _byPiece ? 0 : parseNum(_grams.text.trim()));
      setState(() {
        _picked.clear();
        _grams.clear();
      });
      showToast(context, tr('تم الإرسال، بانتظار الاستلام'));
    } on DataException catch (e) {
      showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = watchBranches(ref);
    if (s == null) return SubPage(title: tr('نقل بضاعة'), child: SizedBox.shrink());
    final c = context.shop;
    final senders = s.sendFrom;
    final from = senders.isEmpty ? null : (senders.contains(_from) ? _from! : senders.first);
    final others = {for (final e in s.names.entries) if (e.key != from) e.key: e.value};
    final to = others.containsKey(_to) ? _to : others.keys.firstOrNull;
    final pieces = [
      for (final p in ref.watch(piecesRepoProvider) == null ? const <ShopPiece>[] : s.b.pieces.available)
        if (s.of(p.id) == from && !s.inTransit(p.id)) p,
    ];
    _picked.removeWhere((id) => !pieces.any((p) => p.id == id));
    Widget label(String t) => Padding(padding: const EdgeInsets.fromLTRB(6, 0, 6, 6), child: Text(t, style: TextStyle(fontSize: 13, color: c.label)));
    Widget gap(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 12), child: w);
    final waiting = [for (final t in s.transfers) if (!t.received && senders.contains(t.from) && !s.canReceive(t.to)) t];

    return SubPage(
      title: senders.isEmpty ? tr('استلام بضاعة') : tr('نقل بضاعة'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in s.incoming)
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('من {0} إلى {1}', [s.names[t.from], s.names[t.to]])),
                  for (final (k, g) in t.grams) KvRow(tr('عيار {0}', [k]), _g(g)),
                  if (t.grams.length > 1) KvRow(tr('المجموع'), _g(t.total)),
                  const SizedBox(height: 10),
                  PillButton(tr('تأكيد الاستلام'), key: ValueKey('confirm_${t.id}'), block: true, onPressed: () {
                    s.confirm(t.id);
                    showToast(context, tr('تم الاستلام ✓'));
                  }),
                ],
              ),
            ),
          if (from != null && to != null) ...[
            if (senders.length > 1) ...[
              label(tr('من')),
              gap(_branch(s.names, senders, from, (v) => setState(() {
                _from = v;
                _picked.clear();
              }))),
            ],
            if (others.length == 1)
              label(tr('إلى {0}', [s.names[to]]))
            else ...[
              label(tr('إلى')),
              gap(_branch(s.names, others.keys.toList(), to, (v) => setState(() => _to = v))),
            ],
            gap(Seg<bool>(options: [(true, tr('بالقطع')), (false, tr('بالجرام'))], value: _byPiece, onChanged: (v) => setState(() => _byPiece = v))),
            if (_byPiece)
              ShopCard(
                child: Column(
                  children: [
                    if (pieces.isEmpty) Text(tr('لا توجد قطع'), style: TextStyle(color: c.label)),
                    for (final p in pieces)
                      Material(type: MaterialType.transparency, child: CheckboxListTile(
                        key: ValueKey('tp_${p.id}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _picked.contains(p.id),
                        title: Text(tr('{0} · عيار {1}', [p.name, p.karat])),
                        secondary: Text(_g(p.weight)),
                        onChanged: (v) => setState(() => v! ? _picked.add(p.id) : _picked.remove(p.id)),
                      )),
                  ],
                ),
              )
            else
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    gap(Seg<int>(options: [for (final k in karatsWith(ref.watch(karatsEnabledProvider) ?? const {})) (k, '$k')], value: _karat, onChanged: (v) => setState(() => _karat = v))),
                    LabeledField(label: tr('الوزن (جم)'), controller: _grams, numeric: true, hint: '0', fieldKey: const ValueKey('trGrams'), onChanged: (_) => setState(() {})),
                    KvRow(tr('المتوفر'), _g(s.stockOf(from, _karat))),
                  ],
                ),
              ),
            PillButton(tr('إرسال النقل'), key: const ValueKey('trSend'), block: true, onPressed: (_byPiece ? _picked.isEmpty : _grams.text.trim().isEmpty) ? null : () => _send(s, from, to)),
          ],
          for (final t in waiting)
            Padding(padding: const EdgeInsets.only(top: 12), child: KvRow(tr('بانتظار استلام {0}', [s.names[t.to]]), _g(t.total))),
        ],
      ),
    );
  }
}
