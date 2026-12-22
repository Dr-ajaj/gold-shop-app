import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/stock_logic.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';

/// المخزون: grams per karat = opening + purchases − sales (opening is editable).
class StockPage extends ConsumerWidget {
  const StockPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final opening = ref.watch(stockOpeningProvider).value ?? const <int, double>{};
    final purchases = ref.watch(allPurchasesProvider).value ?? const <Purchase>[];
    final sales = ref.watch(allSalesProvider).value ?? const <Sale>[];
    final canEdit = ref.watch(currentRoleProvider)?.canEditStock ?? false;
    return SubPage(
      title: 'المخزون',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(tx('المخزون = الرصيد الافتتاحي + المشتريات − المبيعات (بالغرام)', 'المخزون = الرصيد الافتتاحي + المشتريات − المبيعات (بالجرام)'), style: TextStyle(fontSize: 13, color: c.label)),
          ),
          for (final k in karats)
            _KaratCard(
              key: ValueKey('karat$k'),
              karat: k,
              saved: opening[k] ?? 0,
              purchases: purchases,
              sales: sales,
              canEdit: canEdit,
              confirmSave: ref.watch(isShowcaseProvider),
              onSave: (v) async {
                try {
                  await ref.read(stockRepoProvider).setOpening(k, v);
                  return true;
                } on DataException catch (e) {
                  if (context.mounted) showToast(context, e.messageAr);
                  return false;
                }
              },
            ),
        ],
      ),
    );
  }
}

class _KaratCard extends StatefulWidget {
  const _KaratCard({super.key, required this.karat, required this.saved, required this.purchases, required this.sales, required this.canEdit, required this.onSave, this.confirmSave = false});
  final int karat;
  final double saved;
  final List<Purchase> purchases;
  final List<Sale> sales;
  final bool canEdit;

  /// True once stored.
  final Future<bool> Function(double) onSave;

  /// Sample shop: a «حفظ» button, and a message once the amount is stored.
  final bool confirmSave;

  @override
  State<_KaratCard> createState() => _KaratCardState();
}

class _KaratCardState extends State<_KaratCard> {
  late final TextEditingController _ctl = TextEditingController(text: _fmt(widget.saved));
  final _focus = FocusNode();
  double? _draft; // typed value, shown live before it is saved
  bool _savedNow = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  static String _fmt(double v) => v == 0 ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  void _commit() {
    final txt = _ctl.text.trim();
    final v = txt.isEmpty ? 0.0 : parseNum(txt);
    if (v.isFinite && v >= 0) {
      if (v != widget.saved) _save(v);
    } else {
      if (widget.confirmSave) showToast(context, 'أدخل وزناً صحيحاً');
      _ctl.text = _fmt(widget.saved);
    }
    setState(() => _draft = null);
  }

  Future<void> _save(double v) async {
    final ok = await widget.onSave(v);
    if (!ok || !mounted || !widget.confirmSave) return;
    setState(() => _savedNow = true);
    showToast(context, 'تم حفظ رصيد عيار ${widget.karat} ✓');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final line = stockLine(widget.karat, opening: _draft ?? widget.saved, purchases: widget.purchases, sales: widget.sales);
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(
            'عيار ${widget.karat}',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(color: c.value, borderRadius: BorderRadius.circular(999)),
              child: Text('${f2(line.current)} g', textDirection: TextDirection.ltr, style: numberStyle(c, size: 13).copyWith(color: const Color(0xFFF7F3ED))),
            ),
          ),
          LabeledField(
            label: tx('الرصيد الافتتاحي (غ)', 'الرصيد الافتتاحي (جم)'),
            controller: _ctl,
            focusNode: _focus,
            numeric: true,
            readOnly: !widget.canEdit,
            hint: '0',
            fieldKey: ValueKey('opening${widget.karat}'),
            onChanged: (t) {
              final v = t.trim().isEmpty ? 0.0 : parseNum(t);
              setState(() {
                _draft = (v.isFinite && v >= 0) ? v : null;
                _savedNow = false;
              });
            },
          ),
          if (widget.confirmSave && widget.canEdit)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: PillButton(
                _savedNow ? 'تم الحفظ ✓' : 'حفظ',
                key: ValueKey('saveOpening${widget.karat}'),
                size: BtnSize.sm,
                block: true,
                onPressed: _draft == null || _draft == widget.saved ? null : _commit,
              ),
            ),
          KvRow('+ المشتريات', tx('${f2(line.purchased)} غ', '${f2(line.purchased)} جم')),
          KvRow('− المبيعات', tx('${f2(line.sold)} غ', '${f2(line.sold)} جم')),
          const SizedBox(height: 6),
          HeroValue(label: 'المخزون الحالي', value: tx('${f2(line.current)} غ', '${f2(line.current)} جم'), caption: weightWords(line.current.abs()), negative: line.current < 0),
        ],
      ),
    );
  }
}
