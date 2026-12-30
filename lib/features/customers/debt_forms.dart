import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../sales/sale_form_logic.dart';
import '../sales/widgets/sale_form.dart' show PayLineRow;
import '../sales/widgets/ui.dart';

/// Validation of the «+ دين» form: `null` when fine, else the Arabic error.
String? validateStandaloneDebt(String amountText) {
  final a = parseNum(amountText);
  if (!(a.isFinite && a > 0)) return tr('اكتب مبلغ الدفعة المؤجلة');
  return null;
}

/// Result of reading the payment lines of a debt payment.
class DebtPayRead {
  const DebtPayRead({this.error, this.lines = const [], this.rate = 1, this.sumUsd = 0});
  final String? error;
  final List<PaymentLine> lines;
  final double rate;
  final double sumUsd;
  bool get ok => error == null;
}

/// Reads the payment rows against [remainingUsd] (no change line; may not exceed what is left).
DebtPayRead readDebtPayment(List<PayLineDraft> drafts, String rateText, double defaultRate, double remainingUsd, {Map<Currency, double> perUsd = const {}}) {
  final r = readPayments([for (final d in drafts) d.copyWith(method: d.isChange ? PayMethod.cash : d.method)], rateText, defaultRate, perUsd: perUsd);
  if (!r.ok) return DebtPayRead(error: r.error);
  if (r.sum <= 0.000001) return DebtPayRead(error: tr('أدخل المبلغ المدفوع'));
  if (r.sum > remainingUsd + 0.005) return DebtPayRead(error: tx('المبلغ أكبر من الباقي (${LocalCur.money(remainingUsd)})', tr('المبلغ أكبر من المتبقي ({0})', [LocalCur.money(remainingUsd)])));
  return DebtPayRead(lines: r.lines, rate: r.rate, sumUsd: r.sum);
}

/// «+ دين»: a debt not tied to a sale (amount in USD, date, note).
Future<void> showDebtForm(BuildContext context, Customer customer) =>
    showAppSheet<void>(context, title: tr('تسجيل دفعة مؤجلة · {0}', [customer.name]), builder: (_) => _DebtForm(customer: customer));

class _DebtForm extends ConsumerStatefulWidget {
  const _DebtForm({required this.customer});
  final Customer customer;
  @override
  ConsumerState<_DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends ConsumerState<_DebtForm> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late String _date = ref.read(clockProvider).today();
  String _err = '';
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    final e = validateStandaloneDebt(_amount.text);
    if (e != null) {
      setState(() => _err = e);
      return;
    }
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      await ref.read(customersRepoProvider).addDebt(
        CustomerDebt.create(customerId: widget.customer.id, date: _date, amountUsd: LocalCur.parse(_amount.text), note: _note.text.trim()),
      );
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, tr('تم تسجيل الدفعة ✓'));
    } on DataException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = e.messageAr;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(label: tr('المبلغ {0}', [LocalCur.sym]), child: AppInput(controller: _amount, numeric: true, semanticsLabel: tr('مبلغ الدفعة المؤجلة {0}', [LocalCur.nameAr]), hint: '0')),
        Field(
          label: tr('التاريخ'),
          child: PickerBox(
            text: _date,
            semanticsLabel: tr('تاريخ الاستحقاق'),
            onTap: () async {
              final d = await pickDay(context, _date);
              if (d != null && mounted) setState(() => _date = d);
            },
          ),
        ),
        Field(label: tr('ملاحظة'), child: AppInput(controller: _note, semanticsLabel: tr('ملاحظة'), hint: tr('مثلاً: سلفة'))),
        ErrText(_err),
        TwoCols(
          PillButton(label: tr('حفظ'), onPressed: _busy ? null : _save),
          PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.pop(context)),
        ),
      ],
    );
  }
}

/// «تم الدفع»: payment lines (method · currency · amount) against [debt].
Future<void> showDebtPaymentSheet(BuildContext context, Customer customer, Debt debt) =>
    showAppSheet<void>(context, title: tr('تسجيل دفع · {0}', [customer.name]), builder: (_) => _DebtPaymentForm(customer: customer, debt: debt));

class _DebtPaymentForm extends ConsumerStatefulWidget {
  const _DebtPaymentForm({required this.customer, required this.debt});
  final Customer customer;
  final Debt debt;
  @override
  ConsumerState<_DebtPaymentForm> createState() => _DebtPaymentFormState();
}

class _DebtPaymentFormState extends ConsumerState<_DebtPaymentForm> {
  final _rate = TextEditingController();
  final _eur = TextEditingController(text: jsNum(LocalCur.sarPerEur));
  List<PayLineDraft> _lines = [];

  Map<Currency, double> get _perUsd => {Currency.sar: LocalCur.sarPerUsd, Currency.eur: LocalCur.sarPerUsd / parseNum(_eur.text)};
  final _amounts = <TextEditingController>[];
  final _focus = <FocusNode>[];
  String _err = '';
  bool _busy = false;

  double get _remaining => widget.debt.remainingUsd;

  @override
  void initState() {
    super.initState();
    final fx = ref.read(pricesStateProvider).value?.fx?.sell;
    _rate.text = fx == null ? '' : jsNum(fx);
    _setLines([PayLineDraft.fromLine(LocalCur.saudi ? LocalCur.cashLine(_remaining) : PaymentLine(method: PayMethod.cash, currency: Currency.usd, amount: _remaining))]);
  }

  void _setLines(List<PayLineDraft> l) {
    for (final c in _amounts) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    _amounts
      ..clear()
      ..addAll(l.map((x) => TextEditingController(text: x.amountText)));
    _focus
      ..clear()
      ..addAll(l.map((_) => FocusNode()));
    _lines = l;
  }

  List<PayLineDraft> get _drafts => [for (var i = 0; i < _lines.length; i++) _lines[i].copyWith(amountText: _amounts[i].text)];

  @override
  void dispose() {
    _rate.dispose();
    _eur.dispose();
    for (final c in _amounts) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    if (_busy) return;
    final fx = ref.read(pricesStateProvider).value?.fx?.sell ?? 1;
    final r = readDebtPayment(_drafts, _rate.text, fx, _remaining, perUsd: _perUsd);
    if (!r.ok) {
      setState(() => _err = r.error!);
      return;
    }
    setState(() {
      _busy = true;
      _err = '';
    });
    final repo = ref.read(customersRepoProvider);
    try {
      for (final l in r.lines) {
        await repo.addDebtPayment(
          DebtPayment.create(
            customerId: widget.customer.id,
            amount: l.amount,
            method: l.method,
            currency: l.currency,
            rate: l.currency == Currency.syp ? r.rate : l.perUsd,
            saleId: widget.debt.saleId,
            debtId: widget.debt.debtId,
          ),
        );
      }
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, tr('تم ✓'));
    } on DataException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = e.messageAr;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final hasSyp = _lines.any((l) => l.currency == Currency.syp);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: LiraText(tx('الباقي: ${LocalCur.money(_remaining)}', tr('المتبقي: {0}', [LocalCur.money(_remaining)])), style: TextStyle(fontWeight: FontWeight.w700, color: c.value)),
        ),
        Field(
          label: tr('الدفعات'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _lines.length; i++)
                PayLineRow(
                  key: ObjectKey(_amounts[i]),
                  line: _lines[i],
                  amount: _amounts[i],
                  focus: _focus[i],
                  onChanged: (l) => setState(() => _lines = [..._lines]..[i] = l),
                  onRemove: () {
                    if (_lines.length <= 1) {
                      _amounts[i].clear();
                      return;
                    }
                    setState(() => _setLines(_drafts..removeAt(i)));
                  },
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: PillButton(label: tr('+ دفعة'), kind: BtnKind.ghost, small: true, onPressed: () => setState(() => _setLines(_drafts..add(PayLineDraft(currency: LocalCur.payCurrency))))),
              ),
            ],
          ),
        ),
        if (_lines.any((l) => l.currency == Currency.eur))
          Field(
            label: tr('سعر صرف اليورو (ر.س / €)'),
            child: AppInput(controller: _eur, numeric: true, semanticsLabel: tr('سعر صرف اليورو بالريال')),
          ),
        if (hasSyp)
          Field(
            label: tr('سعر السوق (ل.س جديدة / \$)'),
            child: AppInput(controller: _rate, numeric: true, semanticsLabel: tr('سعر السوق ليرة جديدة لكل دولار')),
          ),
        ErrText(_err),
        TwoCols(
          PillButton(label: tr('تم الدفع'), onPressed: _busy ? null : _save),
          PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.pop(context)),
        ),
      ],
    );
  }
}
