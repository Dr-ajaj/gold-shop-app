import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/stock_logic.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import 'stock_log_page.dart';

/// المخزون: grams per karat = opening + purchases − sales (opening is editable).
class StockPage extends ConsumerStatefulWidget {
  const StockPage({super.key});

  @override
  ConsumerState<StockPage> createState() => _StockPageState();
}

class _StockPageState extends ConsumerState<StockPage> {
  bool _searching = false;
  String _q = '';

  /// Optional: type what the scale says; the card then shows the difference.
  Future<void> _weigh(BuildContext context, BranchStore store, String branch, int karat) async {
    final field = TextEditingController();
    final typed = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('عيار $karat', style: const TextStyle(fontSize: 17)),
        content: LabeledField(label: 'الوزن الفعلي (جم)', controller: field, numeric: true, fieldKey: const ValueKey('actualWeight')),
        actions: [
          if (store.weighed.containsKey((branch, karat))) TextButton(onPressed: () => Navigator.pop(dialog, ''), child: const Text('مسح')),
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('إلغاء')),
          TextButton(key: const ValueKey('actualSave'), onPressed: () => Navigator.pop(dialog, field.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (typed == null || !context.mounted) return;
    final v = typed.isEmpty ? null : parseNum(typed);
    if (v != null && !(v.isFinite && v >= 0)) return showToast(context, 'أدخل وزناً صحيحاً');
    store.weigh(branch, karat, v);
  }

  @override
  Widget build(BuildContext context) {
    final branches = watchBranches(ref);
    final mode = branches?.stockMode ?? StockMode.grams;
    final pieces = branches == null ? const <ShopPiece>[] : ref.watch(availablePiecesProvider).value ?? const <ShopPiece>[];
    final c = context.shop;
    final opening = ref.watch(stockOpeningProvider).value ?? const <int, double>{};
    final purchases = ref.watch(allPurchasesProvider).value ?? const <Purchase>[];
    final sales = ref.watch(allSalesProvider).value ?? const <Sale>[];
    // Opening grams are typed per branch, never on «كل الأفرع».
    final canEdit = (ref.watch(currentRoleProvider)?.canEditStock ?? false) && (branches == null || branches.view != null);
    return SubPage(
      title: 'المخزون',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (branches == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(tx('المخزون = الرصيد الافتتاحي + المشتريات − المبيعات (بالغرام)', 'المخزون = الرصيد الافتتاحي + المشتريات − المبيعات (بالجرام)'), style: TextStyle(fontSize: 13, color: c.label)),
          ),
          if (branches != null) ...[
            Row(
              children: [
                const Expanded(child: BranchPicker(bottom: 0)),
                if (branches.lockedTo != null) const Spacer(),
                QuietIcon(Icons.search_rounded, key: const ValueKey('stockSearchOpen'), tooltip: 'بحث', onPressed: () => setState(() {
                  _searching = !_searching;
                  _q = '';
                })),
                if (ref.watch(currentRoleProvider)?.canEditStock ?? false) ...[
                  QuietIcon(Icons.history_rounded, key: const ValueKey('stockLogOpen'), tooltip: 'سجل الحركة', onPressed: () => openStockPage(context, const StockLogPage())),
                ],
                PopupMenuButton<StockMode>(
                  key: const ValueKey('stockMode'),
                  tooltip: 'طريقة العرض',
                  icon: Icon(Icons.tune_rounded, size: 22, color: c.label),
                  initialValue: mode,
                  onSelected: (v) {
                    branches.stockMode = v;
                    branches.show(branches.view);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: StockMode.grams, child: Text('بالجرام')),
                    PopupMenuItem(value: StockMode.pieces, child: Text('بعدد القطع')),
                    PopupMenuItem(value: StockMode.both, child: Text('الاثنان')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_searching) ...[
              TextField(
                key: const ValueKey('stockSearch'),
                autofocus: true,
                onChanged: (v) => setState(() => _q = v.trim()),
                decoration: const InputDecoration(hintText: 'اسم القطعة أو رقمها'),
              ),
              ShopCard(
                child: Column(
                  children: [
                    for (final p in pieces)
                      if (p.name.contains(_q) || '${p.number}'.contains(_q)) KvRow('${p.number} · ${p.name} · عيار ${p.karat}', '${f2(p.weight)} جم'),
                  ],
                ),
              ),
            ],
          ],
          for (final k in karats)
            _KaratCard(
              key: ValueKey('karat$k${branches?.view ?? ''}'),
              karat: k,
              saved: opening[k] ?? 0,
              purchases: purchases,
              sales: sales,
              canEdit: canEdit,
              mode: mode,
              pieceCount: branches == null ? null : pieces.where((p) => p.karat == k).length,
              moved: branches?.moved(k, branches.view) ?? 0,
              sample: branches != null,
              today: branches?.netOn(ref.watch(todayProvider), k, branches.view) ?? 0,
              difference: branches?.view == null ? null : branches!.weighed[(branches.view!, k)],
              onWeigh: branches != null && canEdit ? () => _weigh(context, branches, branches.view!, k) : null,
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
  const _KaratCard({super.key, required this.karat, required this.saved, required this.purchases, required this.sales, required this.canEdit, required this.onSave, this.confirmSave = false, this.mode = StockMode.grams, this.pieceCount, this.moved = 0, this.sample = false, this.today = 0, this.difference, this.onWeigh});
  final int karat;
  final double saved;
  final List<Purchase> purchases;
  final List<Sale> sales;
  final bool canEdit;

  /// True once stored.
  final Future<bool> Function(double) onSave;

  /// Sample shop: a «حفظ» button, and a message once the amount is stored.
  final bool confirmSave;
  final StockMode mode;
  final int? pieceCount;
  final double moved;

  /// Sample shop: the opening grams are typed once, then changed from a pencil.
  final bool sample;

  /// Grams in or out today.
  final double today;

  /// Weighed minus book, the last time this karat was weighed.
  final double? difference;
  final VoidCallback? onWeigh;

  @override
  State<_KaratCard> createState() => _KaratCardState();
}

class _KaratCardState extends State<_KaratCard> {
  late final TextEditingController _ctl = TextEditingController(text: _fmt(widget.saved));
  final _focus = FocusNode();
  double? _draft; // typed value, shown live before it is saved
  bool _savedNow = false;
  bool _editing = false; // sample shop: the pencil was tapped

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      // The sample shop stores the opening grams from «حفظ» only.
      if (!_focus.hasFocus && !widget.sample) _commit();
    });
  }

  @override
  void didUpdateWidget(_KaratCard old) {
    super.didUpdateWidget(old);
    // The stored amount arrived or changed (branch switch): show it.
    if (old.saved != widget.saved && !_focus.hasFocus) _ctl.text = _fmt(widget.saved);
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
    setState(() {
      _savedNow = true;
      _editing = false;
    });
    showToast(context, 'تم حفظ رصيد عيار ${widget.karat} ✓');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final line = stockLine(widget.karat, opening: _draft ?? widget.saved, purchases: widget.purchases, sales: widget.sales, moved: widget.moved);
    if (widget.mode == StockMode.pieces) {
      return ShopCard(child: KvRow('عيار ${widget.karat}', '${widget.pieceCount ?? 0} قطعة'));
    }
    final asksOpening = !widget.sample || (widget.canEdit && (widget.saved == 0 || _editing));
    final notes = [
      if (widget.today != 0) '${ltr('${signedGrams(widget.today)} جم')} اليوم',
      if (widget.difference case final d?) d == 0 ? 'الوزن مطابق' : '${ltr('${signedGrams(d)} جم')} فرق الوزن',
    ];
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
          if (asksOpening) LabeledField(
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
          if (widget.confirmSave && widget.canEdit && asksOpening)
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
          if (!asksOpening)
            Row(
              children: [
                Expanded(child: KvRow('الرصيد الافتتاحي', '${f2(widget.saved)} جم')),
                if (widget.canEdit) QuietIcon(Icons.edit_outlined, key: ValueKey('editOpening${widget.karat}'), tooltip: 'تعديل', onPressed: () => setState(() => _editing = true)),
              ],
            ),
          if (widget.mode == StockMode.both && widget.pieceCount != null) KvRow('عدد القطع', '${widget.pieceCount} قطعة'),
          if (widget.moved != 0) KvRow('± المنقول', '${f2(widget.moved)} جم'),
          KvRow('+ المشتريات', tx('${f2(line.purchased)} غ', '${f2(line.purchased)} جم')),
          KvRow('− المبيعات', tx('${f2(line.sold)} غ', '${f2(line.sold)} جم')),
          const SizedBox(height: 6),
          GestureDetector(
            key: ValueKey('stockNow${widget.karat}'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.onWeigh,
            child: HeroValue(
              label: 'المخزون الحالي',
              value: tx('${f2(line.current)} غ', '${f2(line.current)} جم'),
              caption: [weightWords(line.current.abs()), if (notes.isNotEmpty) '(${notes.join('، ')})'].join('\n'),
              negative: line.current < 0,
            ),
          ),
        ],
      ),
    );
  }
}
