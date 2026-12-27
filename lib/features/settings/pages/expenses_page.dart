import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../domain/dates.dart';
import '../settings_providers.dart';
import '../widgets/kit.dart';
import '../widgets/pay_out_field.dart';

/// Total of the expenses that fall in [ym] (`yyyy-MM`).
double monthExpenseTotal(Iterable<Expense> all, String ym) =>
    all.where((x) => x.date.startsWith(ym)).fold(0.0, (a, x) => a + x.amountUsd);

/// المصاريف: add/list, monthly total.
class ExpensesPage extends ConsumerStatefulWidget {
  const ExpensesPage({super.key});

  @override
  ConsumerState<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends ConsumerState<ExpensesPage> {
  late String _ym;
  late String _date;
  String? _cat;
  final _amount = TextEditingController();
  final _note = TextEditingController();
  String? _error;
  bool _busy = false;
  late final _pay = PayOutController(ref);

  @override
  void initState() {
    super.initState();
    final today = ref.read(clockProvider).today(); // fresh, not a cached day
    _ym = today.substring(0, 7);
    _date = today;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _pay.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (refuseHiddenWrite(context) || _busy) return;
    final a = LocalCur.parse(_amount.text);
    if (!(a > 0)) {
      setState(() => _error = tr('أدخل المبلغ'));
      return;
    }
    final paidBy = _pay.value;
    if (paidBy == null) {
      setState(() => _error = tr('أدخل سعر السوق للّيرة'));
      return;
    }
    final cats = _categories();
    final cat = cats.contains(_cat) ? _cat! : cats.first;
    _busy = true;
    try {
      await ref.read(expensesRepoProvider).add(Expense.create(date: _date, category: cat, amountUsd: a, note: _note.text.trim(), paidBy: paidBy));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
      return;
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    _amount.clear();
    _note.clear();
    setState(() {
      _error = null;
      _ym = _date.substring(0, 7);
    });
    showToast(context, tr('تمت الإضافة ✓'));
  }

  List<String> _categories() {
    final c = ref.read(shopSettingsProvider).value?.expenseCategories ?? Expense.defaultCategories;
    return c.isEmpty ? Expense.defaultCategories : c;
  }

  Future<void> _delete(Expense x) async {
    final ok = await confirmDialog(context, title: tr('حذف المصروف'), message: tr('حذف {0} ({1})؟', [tr(x.category), LocalCur.money(x.amountUsd)]), confirmLabel: tr('حذف'), danger: true);
    if (!ok || !mounted) return;
    try {
      await ref.read(expensesRepoProvider).delete(x.id);
      if (mounted) showToast(context, tr('تم الحذف ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    // New day while open: follow it only if the date was still the old today.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev == null) return;
      setState(() {
        if (_date == prev) _date = next;
        if (_ym == prev.substring(0, 7)) _ym = next.substring(0, 7);
      });
    });
    final thisMonth = ref.watch(todayProvider).substring(0, 7);
    final cats = ref.watch(shopSettingsProvider).value?.expenseCategories ?? Expense.defaultCategories;
    final cat = cats.contains(_cat) ? _cat! : (cats.isEmpty ? Expense.defaultCategories.first : cats.first);
    final expenses = ref.watch(monthExpensesProvider(_ym)).value ?? const <Expense>[];
    final branches = watchBranches(ref);
    return SubPage(
      title: tx('المصاريف', 'المصروفات'),
      child: Builder(
        builder: (context) {
          final list = [...expenses]..sort((a, b) => b.date.compareTo(a.date));
          final total = monthExpenseTotal(expenses, _ym);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const BranchPicker(writes: true),
              ShopCard(
                child: Column(
                  children: [
                    Row(
                      children: [
                        _NavBtn(icon: Icons.chevron_left, label: tr('الشهر السابق'), onTap: () => setState(() => _ym = ymShift(_ym, -1))),
                        Expanded(
                          child: Text(monthLabel(_ym), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: c.value)),
                        ),
                        _NavBtn(icon: Icons.chevron_right, label: tr('الشهر التالي'), onTap: _ym.compareTo(thisMonth) >= 0 ? null : () => setState(() => _ym = ymShift(_ym, 1))),
                      ],
                    ),
                    const SizedBox(height: 10),
                    HeroValue(label: tx('مجموع مصاريف الشهر ${DispCur.sym}', tr('مجموع مصروفات الشهر {0}', [DispCur.sym])), value: DispCur.amt(total), caption: tx('تُخصم من الربح الإجمالي في تقرير الشهر', 'تُخصم من الربح الإجمالي في تقرير الشهر')),
                  ],
                ),
              ),
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardTitle(tr('مصروف جديد')),
                    Seg<String>(small: true, options: [for (final k in (cats.isEmpty ? Expense.defaultCategories : cats)) (k, tr(k))], value: cat, onChanged: (v) => setState(() => _cat = v)),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: LabeledField(label: tr('المبلغ {0}', [LocalCur.sym]), controller: _amount, numeric: true, fieldKey: const ValueKey('xAmt'))),
                        const SizedBox(width: 10),
                        Expanded(child: DateField(label: tr('التاريخ'), value: _date, onChanged: (v) => setState(() => _date = v))),
                      ],
                    ),
                    PayOutField(controller: _pay, onChanged: () => setState(() {})),
                    LabeledField(label: tr('ملاحظة (اختياري)'), controller: _note, fieldKey: const ValueKey('xNote')),
                    ErrorLine(_error),
                    PillButton(tr('إضافة'), block: true, onPressed: _add),
                  ],
                ),
              ),
              if (ref.watch(numbersMaskedProvider))
                const HiddenDataCard()
              else if (list.isEmpty)
                Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(tx('لا توجد مصاريف في هذا الشهر', 'لا توجد مصروفات في هذا الشهر'), style: TextStyle(color: c.label))))
              else
                ...byBranch(context, branches, list, (x) => x.id, (x) => _ExpenseItem(x: x, onDelete: () => _delete(x))),
            ],
          );
        },
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  const _NavBtn({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .4 : 1,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle, color: c.card, border: Border.all(color: c.line, width: .5)),
            child: Icon(icon, color: c.value),
          ),
        ),
      ),
    );
  }
}

class _ExpenseItem extends StatelessWidget {
  const _ExpenseItem({required this.x, required this.onDelete});
  final Expense x;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return ShopCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: tr(x.category),
                    style: TextStyle(fontWeight: FontWeight.w700, color: c.value, fontSize: 16),
                    children: [if (x.note.isNotEmpty) TextSpan(text: ' · ${x.note}', style: TextStyle(fontWeight: FontWeight.w400, color: c.label, fontSize: 13))],
                  ),
                ),
              ),
              TagPill('${ltr(LocalCur.n2(x.amountUsd))} ${LocalCur.sym}'),
            ],
          ),
          KvRow(dayNameAr(x.date), x.date),
          Align(alignment: AlignmentDirectional.centerStart, child: PillButton(tr('حذف'), kind: BtnKind.danger, size: BtnSize.sm, onPressed: onDelete)),
        ],
      ),
    );
  }
}
