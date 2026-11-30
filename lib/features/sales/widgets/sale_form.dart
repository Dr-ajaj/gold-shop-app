/// «بيع جديد» / «تعديل عملية» form card (openForm / liveForm / saveForm).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../sale_form_logic.dart';
import '../sales_providers.dart';
import 'ui.dart';

/// Karat options in the page's order.
const formKarats = [14, 18, 21, 22, 24];

class SaleFormCard extends ConsumerStatefulWidget {
  const SaleFormCard({super.key, required this.request});
  final SaleFormRequest request;

  @override
  ConsumerState<SaleFormCard> createState() => _SaleFormCardState();
}

class _SaleFormCardState extends ConsumerState<SaleFormCard> {
  Sale? get _editing => widget.request.editing;

  late String _date;
  late int _karat;
  final _price = TextEditingController();
  final _weight = TextEditingController();
  final _rate = TextEditingController();
  final _fee = TextEditingController();
  final _note = TextEditingController();
  final _owed = TextEditingController();
  String? _customerId;
  List<PayLineDraft> _lines = const [PayLineDraft()];

  /// Controllers of the payment amounts (same length as [_lines]).
  final List<TextEditingController> _amounts = [];
  final List<FocusNode> _amountFocus = [];

  bool _priceAuto = true;
  String _priceHint = '';
  String _err = '';
  bool _busy = false;

  /// Bumped on every edit so only the live parts rebuild.
  final _tick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    final s = _editing;
    final today = ref.read(todayProvider);
    _date = s?.date ?? today;
    _karat = s?.karat ?? ref.read(selKaratProvider);
    _priceAuto = s == null;
    if (s != null) {
      _price.text = jsNum(s.price);
      _weight.text = jsNum(s.weight);
      _rate.text = jsNum(s.rate ?? _defRate(s.date) ?? 0);
      _setLines(s.lines.map(PayLineDraft.fromLine).toList());
      _fee.text = s.fee > 0 ? jsNum(s.fee) : '';
      _note.text = s.note;
      _customerId = s.customerId;
    } else {
      final r = _defRate(_date);
      _rate.text = r == null ? '' : jsNum(r);
      _setLines(const [PayLineDraft()]);
      _fee.text = _lastFee();
      _customerId = widget.request.customerId;
      _autoPrice();
    }
    for (final c in [_price, _weight, _rate, _fee, _owed]) {
      c.addListener(_bump);
    }
    if (s != null && s.customerId != null && s.debtUsd > 0) {
      // Prefill the debt once the debts stream answers (empty when paid).
      _prefillOwed(s);
    }
  }

  Future<void> _prefillOwed(Sale s) async {
    List<Debt>? debts;
    try {
      debts = await ref.read(customerDebtsProvider(s.customerId!).future);
    } catch (_) {}
    if (!mounted) return;
    final d = debts?.where((x) => x.saleId == s.id).firstOrNull;
    if (d == null) {
      _owed.text = jsNum(s.debtUsd);
    } else if (!d.isPaid) {
      _owed.text = jsNum(d.amountUsd);
    }
  }

  void _bump() => _tick.value++;

  void _setLines(List<PayLineDraft> lines) {
    for (final c in _amounts) {
      c.dispose();
    }
    for (final f in _amountFocus) {
      f.dispose();
    }
    _amounts
      ..clear()
      ..addAll(lines.map((l) => TextEditingController(text: l.amountText)..addListener(_bump)));
    _amountFocus
      ..clear()
      ..addAll(lines.map((_) => FocusNode()));
    _lines = lines;
  }

  List<PayLineDraft> get _drafts => [
    for (var i = 0; i < _lines.length; i++) _lines[i].copyWith(amountText: _amounts[i].text),
  ];

  @override
  void dispose() {
    for (final c in [_price, _weight, _rate, _fee, _note, _owed, ..._amounts]) {
      c.dispose();
    }
    for (final f in _amountFocus) {
      f.dispose();
    }
    _tick.dispose();
    super.dispose();
  }

  // ---- helpers ----

  double? _defRate(String date) {
    final ps = ref.read(pricesStateProvider).value ?? const PricesState();
    final month = ref.read(monthSalesProvider(date.substring(0, 7))).value ?? const <Sale>[];
    return defaultRateFor(date, month, ps);
  }

  /// Rate known for [_date] for the «المستلم بالليرة الجديدة» line.
  double? _dayRate() {
    final month = ref.read(monthSalesProvider(_date.substring(0, 7))).value ?? const <Sale>[];
    final withRate = month.where((s) => s.date == _date && (s.rate ?? 0) > 0).toList();
    if (withRate.isNotEmpty) return withRate.first.rate;
    if (_date == ref.read(todayProvider)) return ref.read(pricesStateProvider).value?.fx?.sell;
    return null;
  }

  String _lastFee() {
    final all = ref.read(allSalesProvider).value ?? const <Sale>[];
    if (all.isEmpty) return '';
    final l = all.reduce((a, b) => (b.createdAt ?? DateTime(0)).isAfter(a.createdAt ?? DateTime(0)) ? b : a);
    return l.fee > 0 ? jsNum(l.fee) : '';
  }

  void _autoPrice() {
    if (_editing != null || !_priceAuto) return;
    final ps = ref.read(pricesStateProvider).value;
    final pick = ref.read(shopSettingsProvider).value?.pricePick ?? Side.sell;
    final p = ps?.usdPerGram(_karat, pick);
    _price.removeListener(_bump);
    _price.text = p == null ? '' : jsNum(p);
    _price.addListener(_bump);
    _priceHint = p == null ? '' : 'من أسعار اليوم · عيار $_karat · الليرة اليوم · ${pick == Side.sell ? 'مبيع' : 'شراء'}';
    _bump();
  }

  void _setKarat(int k) => setState(() {
    _karat = k;
    _priceAuto = true;
    _autoPrice();
  });

  Future<void> _pickDate() async {
    final d = await pickDay(context, _date);
    if (d == null || !mounted) return;
    setState(() {
      _date = d;
      _priceAuto = true;
      _autoPrice();
      if (_editing == null) {
        final r = _defRate(d);
        _rate.text = r == null ? '' : jsNum(r);
      }
    });
  }

  void _addLine({bool change = false}) {
    if (change && _lines.any((l) => l.isChange)) return;
    final drafts = _drafts
      ..add(PayLineDraft(method: change ? PayMethod.change : PayMethod.cash));
    setState(() => _setLines(drafts));
    if (!change) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _amountFocus.last.requestFocus();
      });
    }
  }

  void _removeLine(int i) {
    if (_lines.length <= 1) {
      _amounts[i].clear();
      return;
    }
    final drafts = _drafts..removeAt(i);
    setState(() => _setLines(drafts));
  }

  void _setLine(int i, PayLineDraft l) {
    _lines = [..._lines]..[i] = l;
    setState(() {});
    _bump();
  }

  Future<void> _addCustomer() async {
    final created = await showAppSheet<Customer>(context, title: 'زبون جديد', builder: (_) => const _NewCustomerForm());
    if (created != null && mounted) setState(() => _customerId = created.id);
  }

  Future<void> _save() async {
    if (_busy) return;
    final ps = ref.read(pricesStateProvider).value ?? const PricesState();
    final r = validateSale(
      date: _date,
      karat: _karat,
      priceText: _price.text,
      weightText: _weight.text,
      feeText: _fee.text,
      payLines: _drafts,
      rateText: _rate.text,
      defaultRate: _defRate(_date) ?? ps.fx?.sell ?? 1,
      note: _note.text,
      customerId: _customerId,
      owedText: _owed.text,
    );
    if (r.error != null) {
      setState(() => _err = r.error!);
      return;
    }
    final v = r.values!;
    final all = ref.read(allSalesProvider).value ?? const <Sale>[];
    final dup = all.where(
      (s) => s.id != _editing?.id && s.date == v.date && s.weight == v.weight && s.receivedUsd == v.received && s.price == v.price,
    ).firstOrNull;
    if (dup != null) {
      final ok = await askConfirm(
        context,
        title: 'عملية مكررة؟',
        message: 'في عملية محفوظة بنفس التاريخ والوزن والمبلغ والسعر${dup.note.isNotEmpty ? ' (${dup.note})' : ''}. بدك تحفظها كمان مرة؟',
        okText: 'احفظها',
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _err = 'ما انحفظت — العملية مكررة');
        return;
      }
    }
    // An already-paid debt stays as it is when the field is left empty.
    var debtUsd = v.owed;
    final old = _editing;
    if (old != null && v.customerId == old.customerId && _owed.text.trim().isEmpty && old.debtUsd > 0) {
      final d = ref.read(customerDebtsProvider(old.customerId!)).value?.where((x) => x.saleId == old.id).firstOrNull;
      if (d != null && d.isPaid) debtUsd = old.debtUsd;
    }
    setState(() {
      _busy = true;
      _err = '';
    });
    final repo = ref.read(salesRepoProvider);
    try {
      if (old == null) {
        await repo.add(
          Sale(
            id: newId(),
            date: v.date,
            karat: v.karat,
            price: v.price,
            weight: v.weight,
            receivedUsd: v.received,
            fee: v.fee,
            note: v.note,
            customerId: v.customerId,
            debtUsd: debtUsd,
            payments: v.payments,
            rate: v.rate,
          ),
        );
      } else {
        await repo.update(
          old.copyWith(
            date: v.date,
            karat: v.karat,
            price: v.price,
            weight: v.weight,
            receivedUsd: v.received,
            fee: v.fee,
            note: v.note,
            customerId: () => v.customerId,
            debtUsd: debtUsd,
            payments: v.payments,
            rate: () => v.rate,
          ),
        );
      }
    } on DataException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _err = e.messageAr;
        });
      }
      return;
    }
    if (!mounted) return;
    ref.read(selDateProvider.notifier).set(v.date);
    ref.read(saleModeProvider.notifier).set(SaleMode.day);
    showToast(context, 'تم الحفظ ✓');
    ref.read(saleFormProvider.notifier).close();
  }

  @override
  Widget build(BuildContext context) {
    // A karat picked in the prices card fills a new sale (prototype behaviour).
    ref.listen(selKaratProvider, (_, k) {
      if (_editing == null) _setKarat(k);
    });
    ref.listen(pricesStateProvider.select((s) => s.value?.gold), (_, _) {
      if (_editing == null && _priceAuto) setState(_autoPrice);
    });
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final canAddCustomer = ref.watch(currentRoleProvider.select((r) => r?.canAddCustomers ?? false));
    return GCard(
      semanticsLabel: 'نموذج البيع',
      title: _editing == null ? 'بيع جديد' : 'تعديل عملية',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TwoCols(
            Field(
              label: 'اليوم',
              child: ReadOnlyBox(dayNameAr(_date), numeric: false, semanticsLabel: 'اليوم'),
            ),
            Field(
              label: 'التاريخ',
              child: PickerBox(
                text: _date,
                onTap: _pickDate,
                icon: Icons.calendar_today_outlined,
                semanticsLabel: 'التاريخ',
              ),
            ),
          ),
          TwoCols(
            Field(
              label: 'العيار',
              child: SelectBox<int>(
                value: _karat,
                items: [for (final k in formKarats) (k, '$k')],
                onChanged: _setKarat,
                numeric: true,
                semanticsLabel: 'العيار',
              ),
            ),
            Field(
              label: 'سعر الغرام \$',
              child: AppInput(
                controller: _price,
                numeric: true,
                semanticsLabel: 'سعر الغرام بالدولار',
                onChanged: (_) => setState(() {
                  _priceAuto = false;
                  _priceHint = 'سعر يدوي';
                }),
              ),
            ),
          ),
          if (_priceHint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Transform.translate(offset: const Offset(0, -4), child: SmallText(_priceHint, size: 12)),
            ),
          Field(
            label: 'وزن القطعة (غ)',
            below: ValueListenableBuilder(
              valueListenable: _tick,
              builder: (_, _, _) {
                final w = parseNum(_weight.text);
                return LiveText(w.isFinite && w > 0 ? weightWords(w) : '', key: const ValueKey('saleFormWeightReading'));
              },
            ),
            child: AppInput(controller: _weight, numeric: true, semanticsLabel: 'وزن القطعة بالغرام'),
          ),
          Field(
            label: 'الدفعات',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _lines.length; i++)
                  _PayLineRow(
                    key: ObjectKey(_amounts[i]),
                    line: _lines[i],
                    amount: _amounts[i],
                    focus: _amountFocus[i],
                    onChanged: (l) => _setLine(i, l),
                    onRemove: () => _removeLine(i),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: TwoCols(
                    PillButton(label: '+ دفعة', kind: BtnKind.ghost, small: true, onPressed: _addLine),
                    PillButton(
                      label: '+ الباقي للزبون',
                      kind: BtnKind.ghost,
                      small: true,
                      onPressed: () => _addLine(change: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
          TwoCols(
            Field(
              label: 'سعر السوق (ل.س جديدة / \$)',
              child: AppInput(controller: _rate, numeric: true, semanticsLabel: 'سعر السوق ليرة جديدة لكل دولار'),
            ),
            Field(
              label: 'المبلغ المستلم \$',
              child: ValueListenableBuilder(
                valueListenable: _tick,
                builder: (_, _, _) => ReadOnlyBox(_preview().receivedText, semanticsLabel: 'المبلغ المستلم بالدولار'),
              ),
            ),
          ),
          Field(
            label: 'أجرة الورشة لكل غرام (غ دهب) — اختياري',
            below: ValueListenableBuilder(
              valueListenable: _tick,
              builder: (_, _, _) => LiveText(_preview().feeNote),
            ),
            child: AppInput(controller: _fee, numeric: true, hint: '0.085', semanticsLabel: 'أجرة الورشة لكل غرام'),
          ),
          Field(
            label: 'اسم / وصف القطعة (اختياري)',
            child: AppInput(controller: _note, semanticsLabel: 'اسم أو وصف القطعة'),
          ),
          TwoCols(
            Field(
              label: 'الزبون (اختياري)',
              child: SelectBox<String>(
                value: _customerId ?? '',
                items: [
                  ('', '— بدون —'),
                  for (final cu in customers) (cu.id, cu.name),
                  if (canAddCustomer) ('__new', '+ زبون جديد…'),
                ],
                onChanged: (v) {
                  if (v == '__new') {
                    _addCustomer();
                  } else {
                    setState(() => _customerId = v.isEmpty ? null : v);
                  }
                },
                semanticsLabel: 'الزبون',
              ),
            ),
            Visibility(
              visible: _customerId != null,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Field(
                label: 'باقي عليه \$ (دين)',
                child: AppInput(controller: _owed, numeric: true, hint: '0', semanticsLabel: 'باقي عليه دين بالدولار'),
              ),
            ),
          ),
          ValueListenableBuilder(valueListenable: _tick, builder: (_, _, _) => _Results(preview: _preview(), dayRate: _dayRate())),
          ErrText(_err),
          TwoCols(
            PillButton(label: 'حفظ', onPressed: _busy ? null : _save),
            PillButton(
              label: 'إلغاء',
              kind: BtnKind.ghost,
              onPressed: () => ref.read(saleFormProvider.notifier).close(),
            ),
          ),
        ],
      ),
    );
  }

  SaleFormPreview _preview() {
    final ps = ref.read(pricesStateProvider).value ?? const PricesState();
    return previewSale(
      priceText: _price.text,
      weightText: _weight.text,
      feeText: _fee.text,
      payLines: _drafts,
      rateText: _rate.text,
      defaultRate: _defRate(_date) ?? ps.fx?.sell ?? 1,
      dayRate: _dayRate(),
    );
  }
}

/// Live results (`fRes`).
class _Results extends ConsumerWidget {
  const _Results({required this.preview, required this.dayRate});
  final SaleFormPreview preview;
  final double? dayRate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final mode = ref.watch(liraModeProvider);
    final k = preview.calc;
    if (k == null) {
      return ResultBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SmallText('ستظهر النتيجة بعد تعبئة السعر والوزن والدفعات'),
            if (preview.payError != null) Text(preview.payError!, style: TextStyle(fontSize: 13, color: c.danger)),
          ],
        ),
      );
    }
    return ResultBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Kv('قيمة الدهب \$', f2(k.base)),
          Kv('الربح الإجمالي \$', f2(k.grossUSD)),
          Kv('سعر بيع الغرام \$ (شامل الأجور)', f4(k.sellPerGram)),
          Kv('أجور الغرام \$', f4(k.markupPerGram)),
          Kv('الربح الإجمالي (غ)', f4(k.grossGrams)),
          if (preview.hasFee) Kv('أجور الورشة الإجمالية (غ)', '- ${f4(k.feeGrams)}'),
          HeroBox(
            label: 'صافي الربح (غرام)',
            child: Semantics(label: 'صافي الربح', child: NetText(k.net, key: const ValueKey('saleFormNet'))),
          ),
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              paymentsText(preview.pay.lines, preview.pay.rate, mode, withTotal: true),
              key: const ValueKey('saleFormPayBreakdown'),
              style: TextStyle(fontSize: 13, color: c.value, height: 1.7),
            ),
          ),
          if (dayRate != null && preview.receivedSyp != null)
            Kv('المستلم بالليرة الجديدة', liraText(preview.pay.sum * dayRate!, mode), numeric: false),
        ],
      ),
    );
  }
}

/// One payment row: method · currency · amount · ×.
class _PayLineRow extends StatelessWidget {
  const _PayLineRow({
    super.key,
    required this.line,
    required this.amount,
    required this.focus,
    required this.onChanged,
    required this.onRemove,
  });
  final PayLineDraft line;
  final TextEditingController amount;
  final FocusNode focus;
  final ValueChanged<PayLineDraft> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            flex: 13,
            child: line.isChange
                ? Padding(
                    padding: const EdgeInsetsDirectional.only(start: 4),
                    child: Text(
                      PayMethod.change.labelAr,
                      style: TextStyle(fontSize: 13, color: c.danger, fontWeight: FontWeight.w700),
                    ),
                  )
                : SelectBox<PayMethod>(
                    value: line.method,
                    dense: true,
                    items: [for (final m in [PayMethod.cash, PayMethod.shamcash, PayMethod.card]) (m, m.labelAr)],
                    onChanged: (m) => onChanged(line.copyWith(method: m)),
                    semanticsLabel: 'طريقة الدفع',
                  ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 8,
            child: SelectBox<Currency>(
              value: line.currency,
              dense: true,
              items: const [(Currency.usd, '\$'), (Currency.syp, 'ل.س')],
              onChanged: (cur) => onChanged(line.copyWith(currency: cur)),
              semanticsLabel: 'العملة',
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 10,
            child: AppInput(
              controller: amount,
              focusNode: focus,
              numeric: true,
              dense: true,
              hint: '0',
              textColor: line.isChange ? c.danger : null,
              semanticsLabel: line.isChange ? 'الباقي للزبون' : 'المبلغ',
            ),
          ),
          const SizedBox(width: 6),
          IconCircleButton(
            icon: Icons.close_rounded,
            label: 'حذف الدفعة',
            onTap: onRemove,
            child: Text('×', style: TextStyle(fontSize: 16, color: c.value)),
          ),
        ],
      ),
    );
  }
}

/// Minimal «زبون جديد» sheet used from the sale form's customer select.
class _NewCustomerForm extends ConsumerStatefulWidget {
  const _NewCustomerForm();
  @override
  ConsumerState<_NewCustomerForm> createState() => _NewCustomerFormState();
}

class _NewCustomerFormState extends ConsumerState<_NewCustomerForm> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String _err = '';

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      setState(() => _err = 'أدخل اسم الزبون');
      return;
    }
    try {
      final cu = await ref.read(customersRepoProvider).add(Customer.create(name: n, phone: _phone.text.trim()));
      if (mounted) Navigator.of(context).pop(cu);
    } on DataException catch (e) {
      setState(() => _err = e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Field(label: 'الاسم', child: AppInput(controller: _name, semanticsLabel: 'اسم الزبون')),
      Field(label: 'رقم الموبايل (اختياري)', child: AppInput(controller: _phone, numeric: true, semanticsLabel: 'رقم الموبايل')),
      ErrText(_err),
      TwoCols(
        PillButton(label: 'حفظ', onPressed: _save),
        PillButton(label: 'إلغاء', kind: BtnKind.ghost, onPressed: () => Navigator.of(context).pop()),
      ),
    ],
  );
}
