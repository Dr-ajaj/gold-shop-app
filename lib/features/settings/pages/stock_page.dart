import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/config/shop_config.dart' show ShopColors;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/stock_logic.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import 'stock_log_page.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart' show toolGramsProvider;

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
        title: Text(tr('عيار {0}', [karat]), style: const TextStyle(fontSize: 17)),
        content: LabeledField(label: tr('الوزن الفعلي (جم)'), controller: field, numeric: true, fieldKey: const ValueKey('actualWeight')),
        actions: [
          if (store.weighed.containsKey((branch, karat))) TextButton(onPressed: () => Navigator.pop(dialog, ''), child: Text(tr('مسح'))),
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr('إلغاء'))),
          TextButton(key: const ValueKey('actualSave'), onPressed: () => Navigator.pop(dialog, field.text.trim()), child: Text(tr('حفظ'))),
        ],
      ),
    );
    if (typed == null || !context.mounted) return;
    final v = typed.isEmpty ? null : parseNum(typed);
    if (v != null && !(v.isFinite && v >= 0)) return showToast(context, tr('أدخل وزناً صحيحاً'));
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
      title: tr('المخزون'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (branches == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
            child: Text(HomeShop.saudi ? tx('المخزون = الرصيد الافتتاحي + المشتريات − المبيعات − المسلَّم للورشة + المستلَم منها (بالغرام)', 'المخزون = الرصيد الافتتاحي + المشتريات − المبيعات − المسلَّم للورشة + المستلَم منها (بالجرام)') : tx('المخزون = الرصيد الافتتاحي + المشتريات − المبيعات (بالغرام)', 'المخزون = الرصيد الافتتاحي + المشتريات − المبيعات (بالجرام)'), style: TextStyle(fontSize: 13, color: c.label)),
          ),
          if (branches != null) ...[
            Row(
              children: [
                const Expanded(child: BranchPicker(bottom: 0)),
                if (branches.lockedTo != null) const Spacer(),
                QuietIcon(Icons.search_rounded, key: const ValueKey('stockSearchOpen'), tooltip: tr('بحث'), onPressed: () => setState(() {
                  _searching = !_searching;
                  _q = '';
                })),
                if (ref.watch(currentRoleProvider)?.canEditStock ?? false) ...[
                  QuietIcon(Icons.history_rounded, key: const ValueKey('stockLogOpen'), tooltip: tr('سجل الحركة'), onPressed: () => openStockPage(context, const StockLogPage())),
                ],
                PopupMenuButton<StockMode>(
                  key: const ValueKey('stockMode'),
                  tooltip: tr('طريقة العرض'),
                  icon: Icon(Icons.tune_rounded, size: 22, color: c.label),
                  initialValue: mode,
                  onSelected: (v) {
                    branches.stockMode = v;
                    branches.show(branches.view);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: StockMode.grams, child: Text(tr('بالجرام'))),
                    PopupMenuItem(value: StockMode.pieces, child: Text(tr('بعدد القطع'))),
                    PopupMenuItem(value: StockMode.both, child: Text(tr('الاثنان'))),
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
                decoration: InputDecoration(hintText: tr('اسم القطعة أو رقمها')),
              ),
              ShopCard(
                child: Column(
                  children: [
                    for (final p in pieces)
                      if (p.name.contains(_q) || '${p.number}'.contains(_q)) KvRow(tr('{0} · {1} · عيار {2}', [p.number, p.name, p.karat]), tr('{0} جم', [f2(p.weight)])),
                  ],
                ),
              ),
            ],
          ],
          for (final k in stockKarats(opening: opening, purchases: purchases, sales: sales, more: ref.watch(karatsEnabledProvider) ?? const {}))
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
              tools: ref.watch(toolGramsProvider)(k),
              sample: branches != null,
              today: branches?.netOn(ref.watch(todayProvider), k, branches.view) ?? 0,
              difference: branches?.view == null ? null : branches!.weighed[(branches.view!, k)],
              onWeigh: branches != null && canEdit ? () => _weigh(context, branches, branches.view!, k) : null,
              confirmSave: ref.watch(saudiModeProvider),
              collapsible: ref.watch(saudiModeProvider),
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
  const _KaratCard({super.key, required this.karat, required this.saved, required this.purchases, required this.sales, required this.canEdit, required this.onSave, this.confirmSave = false, this.mode = StockMode.grams, this.pieceCount, this.moved = 0, this.tools = noToolGrams, this.sample = false, this.today = 0, this.difference, this.onWeigh, this.collapsible = false});
  final int karat;

  /// The Saudi base app: a folded card with the karat and its stock big; a tap
  /// opens the opening balance and the moves (his word, 2026-12-28).
  final bool collapsible;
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

  /// Workshop and repair grams (the Saudi base).
  final ToolGrams tools;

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

  /// Folded card open; one still waiting for its opening grams opens by itself.
  late bool _open = widget.canEdit && widget.saved == 0;
  bool _touched = false; // opened or folded by hand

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
    // The stored grams came after the first frame: fold it again.
    if (!_touched && old.saved == 0 && widget.saved != 0 && _draft == null) _open = false;
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  static String _grams(double g) => tx('${f2(g)} غ', tr('{0} جم', [f2(g)]));

  static String _fmt(double v) => v == 0 ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  void _commit() {
    final txt = _ctl.text.trim();
    final v = txt.isEmpty ? 0.0 : parseNum(txt);
    if (v.isFinite && v >= 0) {
      if (v != widget.saved) _save(v);
    } else {
      if (widget.confirmSave) showToast(context, tr('أدخل وزناً صحيحاً'));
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
    showToast(context, tr('تم حفظ رصيد عيار {0} ✓', [widget.karat]));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final line = stockLine(widget.karat, opening: _draft ?? widget.saved, purchases: widget.purchases, sales: widget.sales, moved: widget.moved, tools: widget.tools);
    if (widget.mode == StockMode.pieces) {
      return ShopCard(child: KvRow(tr('عيار {0}', [widget.karat]), tr('{0} قطعة', [widget.pieceCount ?? 0])));
    }
    final asksOpening = !widget.sample || (widget.canEdit && (widget.saved == 0 || _editing));
    final notes = [
      if (widget.today != 0) tr('{0} اليوم', [ltr(tr('{0} جم', [signedGrams(widget.today)]))]),
      if (widget.difference case final d?) d == 0 ? tr('الوزن مطابق') : tr('{0} فرق الوزن', [ltr(tr('{0} جم', [signedGrams(d)]))]),
    ];
    final details = <Widget>[
      if (asksOpening)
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
      if (widget.confirmSave && widget.canEdit && asksOpening)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PillButton(_savedNow ? tr('تم الحفظ ✓') : tr('حفظ'), key: ValueKey('saveOpening${widget.karat}'), size: BtnSize.sm, block: true, onPressed: _draft == null || _draft == widget.saved ? null : _commit),
        ),
      if (!asksOpening)
        Row(
          children: [
            Expanded(child: KvRow(tr('الرصيد الافتتاحي'), tr('{0} جم', [f2(widget.saved)]))),
            if (widget.canEdit) QuietIcon(Icons.edit_outlined, key: ValueKey('editOpening${widget.karat}'), tooltip: tr('تعديل'), onPressed: () => setState(() => _editing = true)),
          ],
        ),
      if (widget.mode == StockMode.both && widget.pieceCount != null) KvRow(tr('عدد القطع'), tr('{0} قطعة', [widget.pieceCount])),
      if (widget.moved != 0) KvRow(tr('± المنقول'), tr('{0} جم', [f2(widget.moved)])),
      KvRow(tr('+ المشتريات'), tx('${f2(line.purchased)} غ', tr('{0} جم', [f2(line.purchased)]))),
      KvRow(tr('− المبيعات'), tx('${f2(line.sold)} غ', tr('{0} جم', [f2(line.sold)]))),
      if (line.toWorkshop != 0) KvRow(tr('− تسليم للورشة'), _grams(line.toWorkshop), key: ValueKey('toWorkshop${widget.karat}')),
      if (line.fromWorkshop != 0) KvRow(tr('+ استلام من الورشة'), _grams(line.fromWorkshop), key: ValueKey('fromWorkshop${widget.karat}')),
      if (line.repairGold != 0) KvRow(tx('− ذهب مضاف للتصليح', '− ذهب مضاف للإصلاح'), _grams(line.repairGold), key: ValueKey('repairGold${widget.karat}')),
    ];
    final caption = [weightWords(line.current.abs()), if (notes.isNotEmpty) '(${notes.join(tr('، '))})'].join('\n');
    if (widget.collapsible) return _folded(c, line, details, caption);
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(
            tr('عيار {0}', [widget.karat]),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(color: c.ink, borderRadius: BorderRadius.circular(999)),
              child: Text(
                '${f2(line.current)} g',
                textDirection: TextDirection.ltr,
                style: numberStyle(c, size: 13).copyWith(color: c.onInk),
              ),
            ),
          ),
          ...details,
          const SizedBox(height: 6),
          GestureDetector(
            key: ValueKey('stockNow${widget.karat}'),
            behavior: HitTestBehavior.opaque,
            onTap: widget.onWeigh,
            child: HeroValue(label: tr('المخزون الحالي'), value: tx('${f2(line.current)} غ', tr('{0} جم', [f2(line.current)])), caption: caption, negative: line.current < 0),
          ),
        ],
      ),
    );
  }

  /// Folded: «عيار 21» and the stock big; open: the opening balance (edit),
  /// the moves, and the weighed difference.
  Widget _folded(ShopColors c, StockLine line, List<Widget> details, String caption) {
    final neg = line.current < 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _open ? c.primary.withValues(alpha: .55) : c.line, width: _open ? 1 : .5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              key: ValueKey('karatFold${widget.karat}'),
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() {
                _open = !_open;
                _touched = true;
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: c.ink, shape: BoxShape.circle),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${widget.karat}', style: numberStyle(c, size: 19).copyWith(color: c.onInk, height: 1.05)),
                          Text(tr('عيار'), style: TextStyle(fontSize: 10, height: 1.1, color: c.onInk)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('المخزون الحالي'), style: TextStyle(fontSize: 12, color: c.label)),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              tx('${f2(line.current)} غ', tr('{0} جم', [f2(line.current)])),
                              key: ValueKey('stockBig${widget.karat}'),
                              style: numberStyle(c, size: 26).copyWith(color: neg ? c.danger : c.value),
                            ),
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: _open ? .5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Icon(Icons.expand_more_rounded, color: c.label),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Divider(color: c.line, height: 1),
                        const SizedBox(height: 12),
                        ...details,
                        const SizedBox(height: 4),
                        GestureDetector(
                          key: ValueKey('stockNow${widget.karat}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onWeigh,
                          child: Text(caption, style: TextStyle(fontSize: 12, height: 1.5, color: c.label)),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
