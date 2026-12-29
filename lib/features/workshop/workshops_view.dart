/// «الورشات» segment (REFERENCE §26) in the approved look of [WorkshopLook]:
/// totals, «+ حركة / + ورشة», one card per workshop, the «حركة ورشة» form,
/// and each workshop's «كشف حساب» page.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart' show selKaratProvider;
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workshop_page.dart';
import 'workshop_providers.dart';

class WorkshopsView extends ConsumerStatefulWidget {
  const WorkshopsView({super.key, this.lead, this.query = ''});

  /// «بحث» (lower-cased): only the workshops that match.
  final String query;

  /// Phone held sideways: the page's head, above this view's own on the start pane.
  final List<Widget>? lead;
  @override
  ConsumerState<WorkshopsView> createState() => _WorkshopsViewState();
}

class _WorkshopsViewState extends ConsumerState<WorkshopsView> {
  bool _form = false;
  final _formKey = GlobalKey();

  void _openForm() {
    setState(() => _form = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _formKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(numbersMaskedProvider)) return const HiddenDataCard();
    final c = context.shop;
    final shops = ref.watch(workshopsProvider).value ?? const <Workshop>[];
    final moves = ref.watch(workshopMovesProvider).value ?? const <WorkshopMove>[];
    final bal = balancesOf(moves);
    final branches = watchBranches(ref);
    final gold = bal.values.fold(0, (a, b) => a + b.goldUnits) / 10000;
    final wages = WorkshopBalance(0, bal.values.fold(0, (a, b) => a + b.wageCents), bal.values.fold(0, (a, b) => a + b.wageGoldUnits));
    final head = <Widget>[
        StatGrid(tiles: [
          StatTile(label: tx('ذهب عند الورشات (غ)', 'الذهب لدى الورش (جم)'), value: f4(gold)),
          StatTile(label: tr('أجور مستحقة'), value: wagesText(wages)),
        ]),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TwoCols(
            PillButton(
              key: const ValueKey('wsAddMove'),
              label: tr('+ حركة'),
              onPressed: () {
                if (shops.isEmpty) {
                  showToast(context, tx('أضف ورشة أولاً', 'أضف ورشة أولاً'));
                  return;
                }
                _openForm();
              },
            ),
            PillButton(
              key: const ValueKey('wsAddShop'),
              label: tr('+ ورشة'),
              kind: BtnKind.ghost,
              onPressed: () => showWorkshopForm(context, ref),
            ),
          ),
        ),
    ];
    final list = <Widget>[
        if (shops.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 24, horizontal: 8),
            child: Center(child: SmallText(tx('لا توجد ورشات بعد. أضف ورشة من «+ ورشة»', 'لا توجد ورش بعد. أضف ورشة من «+ ورشة»'), size: 16)),
          ),
        if (shops.isNotEmpty && widget.query.isNotEmpty && !shops.any((w) => workshopMatches(w, moves, widget.query)))
          Padding(
            key: const ValueKey('wsNoMatch'),
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
            child: Center(child: SmallText(tr('لا نتائج للبحث'), size: 16)),
          ),
        ...byBranch(context, branches, [for (final w in shops) if (workshopMatches(w, moves, widget.query)) w], (w) => w.id, (w) => _WorkshopCard(
            w: w,
            bal: bal[w.id] ?? WorkshopBalance.zero,
            last: moves.where((m) => m.workshopId == w.id).firstOrNull,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkshopPage(workshopId: w.id))),
          )),
        if (_form && shops.isNotEmpty) ...[
          const SizedBox(height: 6),
          MoveFormCard(
            key: _formKey,
            workshops: shops,
            balances: bal,
            onClose: () => setState(() => _form = false),
          ),
        ],
        if (shops.isNotEmpty && !_form)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Center(child: SmallText(tx('اضغط على الورشة لتشوف كشف حسابها', 'اضغط على الورشة لعرض كشف حسابها'), size: 12, color: c.label)),
          ),
    ];
    if (widget.lead != null) return LandPanes(start: [...widget.lead!, ...head], end: list);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...head, ...list]);
  }
}

/// Last move line under a workshop card: «استلام مشغولات · 2026-11-04».
String lastMoveLine(WorkshopMove? m) => m == null ? tx('لا توجد حركات', 'لا توجد حركات') : '${m.kind.label} · ${m.date}';

class _WorkshopCard extends StatelessWidget {
  const _WorkshopCard({required this.w, required this.bal, required this.last, required this.onTap});
  final Workshop w;
  final WorkshopBalance bal;
  final WorkshopMove? last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      key: ValueKey('ws-${w.id}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.line, width: .5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text(w.name, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                  if (w.number != null) Badge2(tr('رقم الورشة {0}', [w.number])),
                ]),
                if (w.phone != null) Kv(tx('موبايل', 'جوال'), w.phone!),
                Kv(tx('ذهب عندها (غ)', 'الذهب لدى الورشة (جم)'), f4(bal.gold)),
                Kv(tx('أجور عليك', 'أجور مستحقة عليك'), wagesText(bal)),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SmallText(bal.settled && last != null ? tx('كشف مغلق · ${last!.date}', tr('كشف مُغلق · {0}', [last!.date])) : lastMoveLine(last), size: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wages left owed, in the units that have a balance: «0.85 $», «0.8500 غ»,
/// or both. «0.00 $» when nothing is owed.
String wagesText(WorkshopBalance b) {
  final parts = [
    if (b.wageCents != 0 || b.wageGoldUnits == 0) '\u2066${LocalCur.n2(b.wage)}\u2069 ${LocalCur.sym}',
    if (b.wageGoldUnits != 0) tx('\u2066${f4(b.wageGold)}\u2069 غ', tr('\u2066{0}\u2069 جم', [f4(b.wageGold)])),
  ];
  return parts.join(' · ');
}

/// Amount in its wage unit: «12.50 $» or «0.8500 غ».
String wageAmountText(double v, WageUnit u) => u == WageUnit.usd ? '\u2066${LocalCur.n2(v)}\u2069 ${LocalCur.sym}' : tx('\u2066${f4(v)}\u2069 غ', tr('\u2066{0}\u2069 جم', [f4(v)]));

/// A rate as typed (0.085), empty when 0.
String rateText(double v) => v > 0 ? jsNum(v) : '';

/// A wage rate as typed: money in the display currency, gold in grams.
String wageRateText(double v, WageUnit u) => v > 0 && u == WageUnit.usd ? LocalCur.input4(v) : rateText(v);

/// Typed wage → saved value (USD, or grams of gold as they are).
double wageInUsd(double v, WageUnit u) => u == WageUnit.usd ? v / LocalCur.value(1) : v;

/// Input with a «غ / $» unit switch beside it (same look as the sale form's
/// «أجرة الورشة لكل غرام»).
class UnitInput extends StatelessWidget {
  const UnitInput({super.key, required this.controller, required this.unit, required this.onUnit, required this.semanticsLabel, this.hint});
  final TextEditingController controller;
  final WageUnit unit;
  final ValueChanged<WageUnit> onUnit;
  final String semanticsLabel;
  final String? hint;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: AppInput(controller: controller, numeric: true, hint: hint, semanticsLabel: semanticsLabel)),
      const SizedBox(width: 8),
      SizedBox(
        width: 112,
        child: SegControl<WageUnit>(
          options: [(WageUnit.gold, tx('غ', 'جم')), (WageUnit.usd, LocalCur.sym)],
          selected: unit,
          onChanged: onUnit,
          margin: EdgeInsets.zero,
          semanticsLabel: tr('وحدة الأجور'),
        ),
      ),
    ],
  );
}

/// «حركة ورشة»: تسليم ذهب / استلام مشغولات / دفع أجور, with what stays at the
/// workshop after it. «استلام مشغولات» follows Abdulrahman's calculation: the
/// loss is the received weight × the workshop's loss rate, the workshop gives
/// back the weight + the loss, and the wage is the rate per gram on the
/// received weight or on the weight with the loss (chosen on the move), in
/// dollars or gold, paid at pickup or left owed. The workshop's own rates
/// fill the fields and can be changed for this move only.
class MoveFormCard extends ConsumerStatefulWidget {
  const MoveFormCard({super.key, required this.workshops, required this.balances, required this.onClose, this.workshopId});
  final List<Workshop> workshops;
  final Map<String, WorkshopBalance> balances;
  final VoidCallback onClose;

  /// Preselected workshop (from its statement page).
  final String? workshopId;

  @override
  ConsumerState<MoveFormCard> createState() => _MoveFormCardState();
}

class _MoveFormCardState extends ConsumerState<MoveFormCard> {
  MoveKind _kind = MoveKind.workIn;
  late String _ws;
  late int _karat;
  final _weight = TextEditingController();
  final _lossRate = TextEditingController();
  final _wageRate = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _tick = ValueNotifier(0);
  WageUnit _unit = WageUnit.usd;
  WageBasis _basis = WageBasis.received;
  bool _paidNow = false;
  String _err = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ws = widget.workshopId ?? widget.workshops.first.id;
    final int? k = ref.read(selKaratProvider);
    _karat = k != null && formKarats.contains(k) ? k : 21;
    _fillFrom(_ws);
    for (final t in [_weight, _lossRate, _wageRate, _amount]) {
      t.addListener(() => _tick.value++);
    }
  }

  @override
  void dispose() {
    for (final t in [_weight, _lossRate, _wageRate, _amount, _note]) {
      t.dispose();
    }
    _tick.dispose();
    super.dispose();
  }

  /// The workshop's own rates and choices into the form.
  void _fillFrom(String id) {
    final w = widget.workshops.where((x) => x.id == id).firstOrNull;
    if (w == null) return;
    _lossRate.text = rateText(w.lossRate);
    _unit = w.wageUnit;
    _wageRate.text = wageRateText(w.wageRate, _unit);
    _basis = w.wageBasis;
    _paidNow = w.paidAtPickup;
  }

  double _n(TextEditingController t) => parseNum(t.text);

  /// Value of an optional field: empty = 0, NaN when not a number.
  double _opt(TextEditingController t) => t.text.trim().isEmpty ? 0 : parseNum(t.text);

  ({double loss, double owed, double wage}) _calc() => workInCalc(
    weight: _n(_weight),
    lossRate: _opt(_lossRate),
    wageRate: wageInUsd(_opt(_wageRate), _unit),
    basis: _basis,
    unit: _unit,
  );

  WorkshopMove? _draft({required String date}) {
    switch (_kind) {
      case MoveKind.goldOut:
        final w = _n(_weight);
        if (!(w > 0)) return null;
        return WorkshopMove.create(workshopId: _ws, date: date, kind: _kind, karat: _karat, weight: w, note: _note.text.trim());
      case MoveKind.workIn:
        final w = _n(_weight), lr = _opt(_lossRate), wr = wageInUsd(_opt(_wageRate), _unit);
        final r = _calc();
        if (!(w > 0) || !r.loss.isFinite || !r.wage.isFinite) return null;
        return WorkshopMove.create(
          workshopId: _ws,
          date: date,
          kind: _kind,
          karat: _karat,
          weight: w,
          loss: r.loss,
          wage: r.wage,
          amount: _paidNow ? r.wage : 0,
          wageUnit: _unit,
          lossRate: lr,
          wageRate: wr,
          wageBasis: _basis,
          note: _note.text.trim(),
        );
      case MoveKind.wagePaid:
        final a = wageInUsd(_n(_amount), _unit);
        if (!(a > 0)) return null;
        return WorkshopMove.create(workshopId: _ws, date: date, kind: _kind, amount: a, wageUnit: _unit, note: _note.text.trim());
    }
  }

  Future<void> _save() async {
    if (_busy || refuseHiddenWrite(context)) return;
    final m = _draft(date: ref.read(clockProvider).today());
    if (m == null) {
      setState(() => _err = switch (_kind) {
            MoveKind.goldOut => tr('أدخل الوزن'),
            MoveKind.workIn => tx('أدخل الوزن المستلم (ونسبة الذهب المكسور والأجرة أرقام)', 'أدخل الوزن المستلم (ويجب أن تكون نسبة الذهب المكسور والأجرة أرقاماً)'),
            MoveKind.wagePaid => tr('أدخل المبلغ'),
          });
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(workshopRepoProvider).addMove(m);
    } on DataException catch (x) {
      if (mounted) {
        setState(() {
          _err = x.messageAr;
          _busy = false;
        });
      }
      return;
    }
    if (!mounted) return;
    showToast(context, tr('تم الحفظ ✓'));
    widget.onClose();
  }

  void _redraw(void Function() f) {
    setState(f);
    _tick.value++;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(displayCurrencyProvider, (_, _) {
      // Amounts typed in the old currency would be read as the new one.
      if (LocalCur.showcase) widget.onClose();
    });
    return GCard(
      title: tr('حركة ورشة'),
      semanticsLabel: tr('نموذج حركة ورشة'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegControl<MoveKind>(
            small: true,
            semanticsLabel: tr('نوع الحركة'),
            options: [for (final k in MoveKind.values) (k, k.label)],
            selected: _kind,
            onChanged: (k) => setState(() {
              _kind = k;
              _err = '';
            }),
          ),
          TwoCols(
            Field(
              label: tr('الورشة'),
              child: SelectBox<String>(
                value: _ws,
                semanticsLabel: tr('الورشة'),
                items: [for (final w in widget.workshops) (w.id, w.name)],
                onChanged: (v) => _redraw(() {
                  _ws = v;
                  _fillFrom(v);
                }),
              ),
            ),
            _kind == MoveKind.wagePaid
                ? const SizedBox.shrink()
                : Field(
                    label: tr('العيار'),
                    child: SelectBox<int>(
                      value: _karat,
                      numeric: true,
                      semanticsLabel: tr('العيار'),
                      items: [for (final k in formKarats) (k, '$k')],
                      onChanged: (k) => setState(() => _karat = k),
                    ),
                  ),
          ),
          if (_kind == MoveKind.workIn) ...[
            TwoCols(
              Field(label: tx('الوزن المستلم (غ)', 'الوزن المستلم (جم)'), child: AppInput(controller: _weight, numeric: true, semanticsLabel: tx('الوزن المستلم بالغرام', 'الوزن المستلم بالجرام'))),
              Field(
                label: tx('نسبة الذهب المكسور لكل غرام', 'نسبة الذهب المكسور لكل جرام'),
                child: AppInput(controller: _lossRate, numeric: true, hint: '0.085', semanticsLabel: tx('نسبة الذهب المكسور لكل غرام', 'نسبة الذهب المكسور لكل جرام')),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: _tick,
              builder: (_, _, _) {
                final r = _calc();
                final ok = _n(_weight) > 0 && r.loss.isFinite;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: LiveText(ok ? tx('الذهب المكسور \u2066${f4(r.loss)}\u2069 غ · المطلوب من الورشة \u2066${f4(r.owed)}\u2069 غ', tr('الذهب المكسور \u2066{0}\u2069 جم · المطلوب من الورشة \u2066{1}\u2069 جم', [f4(r.loss), f4(r.owed)])) : ''),
                );
              },
            ),
            Field(
              label: _unit == WageUnit.usd ? tx('أجرة الورشة لكل غرام (${LocalCur.sym})', tr('أجرة الورشة لكل جرام ({0})', [LocalCur.sym])) : tx('أجرة الورشة لكل غرام (غ ذهب)', 'أجرة الورشة لكل جرام (جم ذهب)'),
              child: UnitInput(
                controller: _wageRate,
                unit: _unit,
                hint: _unit == WageUnit.usd ? '5' : '0.085',
                semanticsLabel: tx('أجرة الورشة لكل غرام', 'أجرة الورشة لكل جرام'),
                onUnit: (u) => _redraw(() => _unit = u),
              ),
            ),
            Field(
              label: tr('الأجرة محسوبة على'),
              child: SegControl<WageBasis>(
                small: true,
                semanticsLabel: tr('الأجرة محسوبة على'),
                options: [for (final b in WageBasis.values) (b, b.label)],
                selected: _basis,
                onChanged: (b) => _redraw(() => _basis = b),
              ),
            ),
            Field(
              label: tr('الأجور'),
              child: SegControl<bool>(
                small: true,
                semanticsLabel: tr('الأجور'),
                options: [(false, tx('المتبقي عليّ', 'تبقى مستحقة')), (true, tx('قُبضت كاملة', 'دُفعت كاملة'))],
                selected: _paidNow,
                onChanged: (v) => _redraw(() => _paidNow = v),
              ),
            ),
          ],
          if (_kind == MoveKind.goldOut)
            Field(label: tx('الوزن (غ)', 'الوزن (جم)'), child: AppInput(controller: _weight, numeric: true, semanticsLabel: tx('الوزن بالغرام', 'الوزن بالجرام'))),
          if (_kind == MoveKind.wagePaid)
            Field(
              label: _unit == WageUnit.usd ? tr('المبلغ ({0})', [LocalCur.sym]) : tx('المبلغ (غ ذهب)', 'المبلغ (جم ذهب)'),
              child: UnitInput(
                controller: _amount,
                unit: _unit,
                semanticsLabel: tr('المبلغ'),
                onUnit: (u) => _redraw(() => _unit = u),
              ),
            ),
          Field(label: tr('ملاحظة'), child: AppInput(controller: _note, semanticsLabel: tr('ملاحظة'))),
          ValueListenableBuilder(
            valueListenable: _tick,
            builder: (_, _, _) {
              final before = widget.balances[_ws] ?? WorkshopBalance.zero;
              final m = _draft(date: '');
              final after = m == null ? before : before + m;
              if (_kind == MoveKind.wagePaid) {
                final v = _unit == WageUnit.usd ? after.wage : after.wageGold;
                return ResultBox(
                  child: HeroBox(
                    label: _unit == WageUnit.usd ? tx('المتبقي عليك أجور ${LocalCur.sym}', tr('الأجور المتبقية عليك {0}', [LocalCur.sym])) : tx('المتبقي عليك أجور (غ)', 'الأجور المتبقية عليك (جم)'),
                    child: NetText(v, text: _unit == WageUnit.usd ? LocalCur.n2(v) : f4(v), suffix: ''),
                  ),
                );
              }
              final g = after.gold;
              return ResultBox(
                child: HeroBox(
                  label: tx('المتبقي عند الورشة بعد هذه الحركة (غ)', 'المتبقي لدى الورشة بعد هذه الحركة (جم)'),
                  footer: _kind == MoveKind.workIn
                      ? Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: SmallText(tx('والمتبقي عليك أجور: ${wagesText(after)}', tr('والأجور المتبقية عليك: {0}', [wagesText(after)])), size: 12),
                        )
                      : null,
                  child: NetText(g, text: f4(g), suffix: ''),
                ),
              );
            },
          ),
          ErrText(_err),
          TwoCols(
            PillButton(key: const ValueKey('wsMoveSave'), label: tr('حفظ'), onPressed: _busy ? null : _save),
            PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: widget.onClose),
          ),
        ],
      ),
    );
  }
}

/// «+ ورشة» / edit: name (required), number and mobile (optional), and the
/// workshop's own calculation: loss rate, wage per gram and its unit, what
/// the wage is counted on, and whether it takes its wages at pickup.
Future<void> showWorkshopForm(BuildContext context, WidgetRef ref, {Workshop? editing}) => showAppSheet<void>(
  context,
  title: editing == null ? tr('ورشة جديدة') : tr('تعديل الورشة'),
  builder: (_) => _WorkshopForm(editing: editing),
);

class _WorkshopForm extends ConsumerStatefulWidget {
  const _WorkshopForm({this.editing});
  final Workshop? editing;
  @override
  ConsumerState<_WorkshopForm> createState() => _WorkshopFormState();
}

class _WorkshopFormState extends ConsumerState<_WorkshopForm> {
  late final _name = TextEditingController(text: widget.editing?.name ?? '');
  late final _number = TextEditingController(text: widget.editing?.number ?? '');
  late final _phone = TextEditingController(text: widget.editing?.phone ?? '');
  late final _lossRate = TextEditingController(text: rateText(widget.editing?.lossRate ?? 0));
  late final _wageRate = TextEditingController(text: wageRateText(widget.editing?.wageRate ?? 0, widget.editing?.wageUnit ?? WageUnit.usd));
  late WageUnit _unit = widget.editing?.wageUnit ?? WageUnit.usd;
  late WageBasis _basis = widget.editing?.wageBasis ?? WageBasis.received;
  late bool _paidNow = widget.editing?.paidAtPickup ?? false;
  String _err = '';

  @override
  void dispose() {
    for (final t in [_name, _number, _phone, _lossRate, _wageRate]) {
      t.dispose();
    }
    super.dispose();
  }

  double _opt(TextEditingController t) => t.text.trim().isEmpty ? 0 : parseNum(t.text);

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _err = tr('اكتب اسم الورشة'));
      return;
    }
    final lr = _opt(_lossRate), wr = wageInUsd(_opt(_wageRate), _unit);
    if (!(lr >= 0) || !(wr >= 0)) {
      setState(() => _err = tx('يجب أن تكون نسبة الذهب المكسور والأجرة أرقاماً', 'يجب أن تكون نسبة الذهب المكسور والأجرة أرقاماً'));
      return;
    }
    final old = widget.editing;
    final w = old == null
        ? Workshop.create(
            name: _name.text,
            number: _number.text,
            phone: _phone.text,
            lossRate: lr,
            wageRate: wr,
            wageUnit: _unit,
            wageBasis: _basis,
            paidAtPickup: _paidNow,
          )
        : old.copyWith(
            name: _name.text.trim(),
            number: () => _number.text,
            phone: () => _phone.text,
            lossRate: lr,
            wageRate: wr,
            wageUnit: _unit,
            wageBasis: _basis,
            paidAtPickup: _paidNow,
          );
    try {
      await ref.read(workshopRepoProvider).saveWorkshop(w);
    } on DataException catch (x) {
      if (mounted) setState(() => _err = x.messageAr);
      return;
    }
    if (!mounted) return;
    showToast(context, tr('تم الحفظ ✓'));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(label: tr('اسم الورشة'), child: AppInput(key: const ValueKey('wsName'), controller: _name, semanticsLabel: tr('اسم الورشة'))),
      TwoCols(
        Field(label: tr('رقم الورشة (اختياري)'), child: AppInput(controller: _number, semanticsLabel: tr('رقم الورشة'))),
        Field(label: tx('موبايل (اختياري)', 'جوال (اختياري)'), child: AppInput(controller: _phone, semanticsLabel: tx('موبايل الورشة', 'جوال الورشة'))),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: SmallText(tx('حساب الورشة (يُملأ تلقائياً مع كل حركة، ويمكن تغييره للحركة وحدها)', 'حساب الورشة (يُعبّأ تلقائياً في كل حركة، ويمكن تعديله لكل حركة على حدة)'), size: 12, bold: true),
      ),
      Field(
        label: tx('نسبة الذهب المكسور لكل غرام (اختياري)', 'نسبة الذهب المكسور لكل جرام (اختياري)'),
        child: AppInput(key: const ValueKey('wsLossRate'), controller: _lossRate, numeric: true, hint: '0.085', semanticsLabel: tx('نسبة الذهب المكسور لكل غرام', 'نسبة الذهب المكسور لكل جرام')),
      ),
      Field(
        label: _unit == WageUnit.usd ? tx('أجرة الورشة لكل غرام (${LocalCur.sym}) — اختياري', tr('أجرة الورشة لكل جرام ({0}) — اختياري', [LocalCur.sym])) : tx('أجرة الورشة لكل غرام (غ ذهب) — اختياري', 'أجرة الورشة لكل جرام (جم ذهب) — اختياري'),
        child: UnitInput(
          controller: _wageRate,
          unit: _unit,
          hint: _unit == WageUnit.usd ? '5' : '0.085',
          semanticsLabel: tx('أجرة الورشة لكل غرام', 'أجرة الورشة لكل جرام'),
          onUnit: (u) => setState(() => _unit = u),
        ),
      ),
      Field(
        label: tr('الأجرة محسوبة على'),
        child: SegControl<WageBasis>(
          small: true,
          semanticsLabel: tr('الأجرة محسوبة على'),
          options: [for (final b in WageBasis.values) (b, b.label)],
          selected: _basis,
          onChanged: (b) => setState(() => _basis = b),
        ),
      ),
      Field(
        label: tx('الأجور وقت الاستلام', 'الأجور عند الاستلام'),
        child: SegControl<bool>(
          small: true,
          semanticsLabel: tx('الأجور وقت الاستلام', 'الأجور عند الاستلام'),
          options: [(false, tx('المتبقي عليّ', 'تبقى مستحقة')), (true, tx('تُقبض كاملة', 'تُدفع كاملة'))],
          selected: _paidNow,
          onChanged: (v) => setState(() => _paidNow = v),
        ),
      ),
      ErrText(_err),
      TwoCols(
        PillButton(key: const ValueKey('wsSave'), label: tr('حفظ'), onPressed: _save),
        PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.of(context).pop()),
      ),
    ],
  );
}
