/// «الورشات» segment (REFERENCE §26) in the approved look of [WorkshopLook]:
/// totals, «+ حركة / + ورشة», one card per workshop, the «حركة ورشة» form,
/// and each workshop's «كشف حساب» page.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart' show selKaratProvider;
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workshop_page.dart';
import 'workshop_providers.dart';

class WorkshopsView extends ConsumerStatefulWidget {
  const WorkshopsView({super.key});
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
    final gold = bal.values.fold(0, (a, b) => a + b.goldUnits) / 10000;
    final wage = bal.values.fold(0, (a, b) => a + b.wageCents) / 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(tiles: [
          StatTile(label: 'دهب عند الورشات (غ)', value: f4(gold)),
          StatTile(label: r'أجور مستحقة $', value: f2(wage)),
        ]),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TwoCols(
            PillButton(
              key: const ValueKey('wsAddMove'),
              label: '+ حركة',
              onPressed: () {
                if (shops.isEmpty) {
                  showToast(context, 'ضيف ورشة أول');
                  return;
                }
                _openForm();
              },
            ),
            PillButton(
              key: const ValueKey('wsAddShop'),
              label: '+ ورشة',
              kind: BtnKind.ghost,
              onPressed: () => showWorkshopForm(context, ref),
            ),
          ),
        ),
        if (shops.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24, horizontal: 8),
            child: Center(child: SmallText('ما في ورشات لسا. ضيف ورشة من «+ ورشة»', size: 16)),
          ),
        for (final w in shops)
          _WorkshopCard(
            w: w,
            bal: bal[w.id] ?? WorkshopBalance.zero,
            last: moves.where((m) => m.workshopId == w.id).firstOrNull,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkshopPage(workshopId: w.id))),
          ),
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
            child: Center(child: SmallText('اضغط على الورشة لتشوف كشف حسابها', size: 12, color: c.label)),
          ),
      ],
    );
  }
}

/// Last move line under a workshop card: «استلام شغل · 2026-11-04».
String lastMoveLine(WorkshopMove? m) => m == null ? 'ما في حركات' : '${m.kind.label} · ${m.date}';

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
                  if (w.number != null) Badge2('رقم الورشة ${w.number}'),
                ]),
                if (w.phone != null) Kv('موبايل', w.phone!),
                Kv('دهب عندها (غ)', f4(bal.gold)),
                Kv(r'أجور عليك $', f2(bal.wage)),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: SmallText(bal.settled && last != null ? 'كشف مسكّر · ${last!.date}' : lastMoveLine(last), size: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «حركة ورشة»: تسليم دهب / استلام شغل / دفع أجور, with what stays at the
/// workshop after it.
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
  final _loss = TextEditingController();
  final _wage = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _tick = ValueNotifier(0);
  String _err = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ws = widget.workshopId ?? widget.workshops.first.id;
    final int? k = ref.read(selKaratProvider);
    _karat = k != null && formKarats.contains(k) ? k : 21;
    for (final t in [_weight, _loss, _wage, _amount]) {
      t.addListener(() => _tick.value++);
    }
  }

  @override
  void dispose() {
    for (final t in [_weight, _loss, _wage, _amount, _note]) {
      t.dispose();
    }
    _tick.dispose();
    super.dispose();
  }

  double _n(TextEditingController t) => parseNum(t.text);

  /// Value of an optional field: empty = 0, NaN when not a number.
  double _opt(TextEditingController t) => t.text.trim().isEmpty ? 0 : parseNum(t.text);

  WorkshopMove? _draft({required String date}) {
    switch (_kind) {
      case MoveKind.goldOut:
        final w = _n(_weight);
        if (!(w > 0)) return null;
        return WorkshopMove.create(workshopId: _ws, date: date, kind: _kind, karat: _karat, weight: w, note: _note.text.trim());
      case MoveKind.workIn:
        final w = _n(_weight), l = _opt(_loss), g = _opt(_wage);
        if (!(w > 0) || !(l >= 0) || !(g >= 0)) return null;
        return WorkshopMove.create(workshopId: _ws, date: date, kind: _kind, karat: _karat, weight: w, loss: l, wage: g, note: _note.text.trim());
      case MoveKind.wagePaid:
        final a = _n(_amount);
        if (!(a > 0)) return null;
        return WorkshopMove.create(workshopId: _ws, date: date, kind: _kind, amount: a, note: _note.text.trim());
    }
  }

  Future<void> _save() async {
    if (_busy || refuseHiddenWrite(context)) return;
    final m = _draft(date: ref.read(clockProvider).today());
    if (m == null) {
      setState(() => _err = switch (_kind) {
            MoveKind.goldOut => 'أدخل الوزن',
            MoveKind.workIn => 'أدخل الوزن المستلم (والهالك والأجرة أرقام)',
            MoveKind.wagePaid => 'أدخل المبلغ',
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
    showToast(context, 'تم الحفظ ✓');
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    return GCard(
      title: 'حركة ورشة',
      semanticsLabel: 'نموذج حركة ورشة',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegControl<MoveKind>(
            small: true,
            semanticsLabel: 'نوع الحركة',
            options: [for (final k in MoveKind.values) (k, k.label)],
            selected: _kind,
            onChanged: (k) => setState(() {
              _kind = k;
              _err = '';
            }),
          ),
          TwoCols(
            Field(
              label: 'الورشة',
              child: SelectBox<String>(
                value: _ws,
                semanticsLabel: 'الورشة',
                items: [for (final w in widget.workshops) (w.id, w.name)],
                onChanged: (v) => setState(() => _ws = v),
              ),
            ),
            _kind == MoveKind.wagePaid
                ? const SizedBox.shrink()
                : Field(
                    label: 'العيار',
                    child: SelectBox<int>(
                      value: _karat,
                      numeric: true,
                      semanticsLabel: 'العيار',
                      items: [for (final k in formKarats) (k, '$k')],
                      onChanged: (k) => setState(() => _karat = k),
                    ),
                  ),
          ),
          if (_kind == MoveKind.workIn) ...[
            TwoCols(
              Field(label: 'الوزن المستلم (غ)', child: AppInput(controller: _weight, numeric: true, semanticsLabel: 'الوزن المستلم بالغرام')),
              Field(label: 'الهالك (غ)', child: AppInput(controller: _loss, numeric: true, semanticsLabel: 'الهالك بالغرام')),
            ),
            Field(label: r'أجرة الورشة $', child: AppInput(controller: _wage, numeric: true, semanticsLabel: 'أجرة الورشة بالدولار')),
          ],
          if (_kind == MoveKind.goldOut)
            Field(label: 'الوزن (غ)', child: AppInput(controller: _weight, numeric: true, semanticsLabel: 'الوزن بالغرام')),
          if (_kind == MoveKind.wagePaid)
            Field(label: r'المبلغ $', child: AppInput(controller: _amount, numeric: true, semanticsLabel: 'المبلغ بالدولار')),
          Field(label: 'ملاحظة', child: AppInput(controller: _note, semanticsLabel: 'ملاحظة')),
          ValueListenableBuilder(
            valueListenable: _tick,
            builder: (_, _, _) {
              final before = widget.balances[_ws] ?? WorkshopBalance.zero;
              final m = _draft(date: '');
              final after = m == null ? null : before + m;
              if (_kind == MoveKind.wagePaid) {
                final v = (after ?? before).wage;
                return ResultBox(child: HeroBox(label: r'بيضل عليك أجور $', child: NetText(v, text: f2(v), suffix: '')));
              }
              final g = (after ?? before).gold;
              return ResultBox(
                child: HeroBox(
                  label: 'بيضل عند الورشة بعد هالحركة (غ)',
                  footer: _kind == MoveKind.workIn
                      ? Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: SmallText('وبيضل عليك أجور: \u2066${f2((after ?? before).wage)}\u2069 \$', size: 12),
                        )
                      : null,
                  child: NetText(g, text: f4(g), suffix: ''),
                ),
              );
            },
          ),
          ErrText(_err),
          TwoCols(
            PillButton(key: const ValueKey('wsMoveSave'), label: 'حفظ', onPressed: _busy ? null : _save),
            PillButton(label: 'إلغاء', kind: BtnKind.ghost, onPressed: widget.onClose),
          ),
        ],
      ),
    );
  }
}

/// «+ ورشة» / edit: name (required), number and mobile (optional).
Future<void> showWorkshopForm(BuildContext context, WidgetRef ref, {Workshop? editing}) => showAppSheet<void>(
  context,
  title: editing == null ? 'ورشة جديدة' : 'تعديل الورشة',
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
  String _err = '';

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    if (_name.text.trim().isEmpty) {
      setState(() => _err = 'اكتب اسم الورشة');
      return;
    }
    final old = widget.editing;
    final w = old == null
        ? Workshop.create(name: _name.text, number: _number.text, phone: _phone.text)
        : old.copyWith(name: _name.text.trim(), number: () => _number.text, phone: () => _phone.text);
    try {
      await ref.read(workshopRepoProvider).saveWorkshop(w);
    } on DataException catch (x) {
      if (mounted) setState(() => _err = x.messageAr);
      return;
    }
    if (!mounted) return;
    showToast(context, 'تم الحفظ ✓');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(label: 'اسم الورشة', child: AppInput(key: const ValueKey('wsName'), controller: _name, semanticsLabel: 'اسم الورشة')),
      TwoCols(
        Field(label: 'رقم الورشة (اختياري)', child: AppInput(controller: _number, semanticsLabel: 'رقم الورشة')),
        Field(label: 'موبايل (اختياري)', child: AppInput(controller: _phone, semanticsLabel: 'موبايل الورشة')),
      ),
      ErrText(_err),
      TwoCols(
        PillButton(key: const ValueKey('wsSave'), label: 'حفظ', onPressed: _save),
        PillButton(label: 'إلغاء', kind: BtnKind.ghost, onPressed: () => Navigator.of(context).pop()),
      ),
    ],
  );
}
