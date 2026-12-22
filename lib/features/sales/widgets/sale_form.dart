/// «بيع جديد» / «تعديل عملية» form card (openForm / liveForm / saveForm).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../sale_drafts.dart';
import '../sale_form_logic.dart';
import '../sales_providers.dart';
import 'shamcash_qr.dart';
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
  SaleDraft? get _draft => widget.request.draft;

  /// Changing a draft without issuing it: the form only saves the draft.
  bool get _draftOnly => _draft != null && !widget.request.issue;

  late String _date;
  late int _karat;
  final _price = TextEditingController();
  final _weight = TextEditingController();
  final _rate = TextEditingController();
  final _fee = TextEditingController();
  bool _feeUsd = false; // أجرة الورشة: غ (افتراضي) أو دولار
  final _note = TextEditingController();
  final _owed = TextEditingController();
  String? _customerId;
  List<PayLineDraft> _lines = const [PayLineDraft()];

  /// Controllers of the payment amounts (same length as [_lines]).
  final List<TextEditingController> _amounts = [];
  final List<FocusNode> _amountFocus = [];

  bool _priceAuto = true;
  bool _dateAuto = true; // not picked by hand (drafts move it to today)
  String _priceHint = '';
  String _err = '';
  bool _busy = false;

  /// Pieces already added to this customer's basket (new sale only).
  final List<BasketPiece> _pieces = [];

  /// Bumped on every edit so only the live parts rebuild.
  final _tick = ValueNotifier<int>(0);

  // Showcase: a new sale or an open draft that is closed without saving is
  // kept as a draft by itself. Captured early: `ref` is gone in [dispose].
  SaleDraftsNotifier? _autoDrafts;
  ScaffoldMessengerState? _messenger;
  bool _saved = false; // saved as a sale or as a draft already
  String? _opened; // what the form held when it opened

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
  }

  @override
  void initState() {
    super.initState();
    final s = _editing;
    final today = ref.read(clockProvider).today(); // fresh, not a cached day
    _date = s?.date ?? today;
    _karat = s?.karat ?? ref.read(selKaratProvider);
    _priceAuto = s == null;
    final d = _draft;
    if (d != null) {
      _loadDraft(d, today);
    } else if (s != null) {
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
    if (s == null && ref.read(draftsEnabledProvider)) {
      _autoDrafts = ref.read(saleDraftsProvider.notifier);
      _opened = _typed();
    }
  }

  void _loadDraft(SaleDraft d, String today) {
    _dateAuto = d.dateAuto;
    _date = d.dateAuto ? today : d.date;
    _karat = d.karat;
    _price.text = d.priceText;
    _weight.text = d.weightText;
    _rate.text = d.rateText;
    _setLines(d.lines);
    _fee.text = d.feeText;
    _feeUsd = d.feeUsd;
    _note.text = d.note;
    _owed.text = d.owedText;
    _customerId = d.customerId;
    _pieces.addAll(d.pieces);
    _priceAuto = d.priceAuto;
    _autoPrice(); // today's price, unless it was typed by hand
    if (!d.priceAuto) _priceHint = 'سعر يدوي';
  }

  /// What the user typed or picked (not what the app fills in by itself).
  String _typed() => [
    if (!_dateAuto) _date,
    if (!_priceAuto) _price.text,
    _weight.text,
    _fee.text,
    _note.text,
    _owed.text,
    _customerId,
    for (final l in _drafts) '${l.method.name} ${l.currency.name} ${l.amountText}',
    for (final p in _pieces) '${p.karat} ${p.weight} ${p.note}',
  ].join('|');

  SaleDraft _snapshot() => SaleDraft(
      id: _draft?.id ?? newId(),
      savedAt: DateTime.now(),
      date: _date,
      dateAuto: _dateAuto,
      karat: _karat,
      priceText: _price.text,
      priceAuto: _priceAuto,
      weightText: _weight.text,
      rateText: _rate.text,
      feeText: _fee.text,
      feeUsd: _feeUsd,
      note: _note.text,
      owedText: _owed.text,
      customerId: _customerId,
      lines: _drafts,
      pieces: List.of(_pieces),
    );

  /// Called from [dispose], so the list is changed right after this frame.
  void _autoSave() {
    final drafts = _autoDrafts;
    if (drafts == null || _saved || _typed() == _opened) return;
    final d = _snapshot();
    if (!d.hasContent) return;
    final messenger = _messenger;
    Future.microtask(() {
      if (!drafts.alive) return; // the showcase itself was closed
      drafts.save(d);
      if (messenger != null && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('تم حفظ المسودة تلقائيًا ✓', textAlign: TextAlign.center),
              duration: Duration(milliseconds: 2200),
              shape: StadiumBorder(),
            ),
          );
      }
    });
  }

  void _saveDraft() {
    if (_busy) return;
    final d = _snapshot();
    if (!d.hasContent) {
      setState(() => _err = 'أدخل وزن القطعة أو وصفها أو اختر العميل لحفظ المسودة');
      return;
    }
    _saved = true;
    ref.read(saleDraftsProvider.notifier).save(d);
    showToast(context, 'تم حفظ المسودة ✓');
    ref.read(saleFormProvider.notifier).close();
  }

  /// The draft became a real sale: it leaves the drafts list.
  void _draftIssued() {
    _saved = true;
    final d = _draft;
    if (d != null) ref.read(saleDraftsProvider.notifier).remove(d.id);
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
    _autoSave(); // before the fields are thrown away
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
    if (_date == ref.read(clockProvider).today()) return ref.read(pricesStateProvider).value?.fx?.sell;
    return null;
  }

  /// Switch the fee unit, keeping the typed amount's meaning
  /// (غ → \$: × gram price; \$ → غ: ÷ gram price).
  void _setFeeUsd(bool usd) {
    if (usd == _feeUsd) return;
    final v = parseNum(_fee.text);
    final p = parseNum(_price.text);
    if (_fee.text.trim().isNotEmpty && v.isFinite && p.isFinite && p > 0) {
      final n = usd ? v * p : v / p;
      _fee.text = usd ? jsNum((n * 100).round() / 100) : jsNum((n * 10000).round() / 10000);
    }
    setState(() => _feeUsd = usd);
    _tick.value++;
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
    _priceHint = '';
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
      _dateAuto = false;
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

  /// Validates the piece now in the fields, adds it to the basket and empties
  /// weight + name for the next one (karat, price, fee stay).
  void _addPiece() {
    final r = validateSale(
      date: _date,
      karat: _karat,
      priceText: _price.text,
      weightText: _weight.text,
      feeText: _fee.text,
      payLines: const [PayLineDraft(amountText: '1')],
      rateText: '1',
      defaultRate: 1,
      note: _note.text,
      customerId: null,
      owedText: '',
      feeUsd: _feeUsd,
    );
    if (r.error != null) {
      setState(() => _err = r.error!);
      return;
    }
    final v = r.values!;
    setState(() {
      _err = '';
      _pieces.add(BasketPiece(karat: v.karat, price: v.price, weight: v.weight, fee: v.fee, note: v.note));
      _weight.clear();
      _note.clear();
    });
    _bump();
  }

  /// Saves every basket piece (plus the one in the fields, when filled) as its
  /// own sale; payments and the owed amount are split by each piece's value.
  Future<void> _saveBasket() async {
    if (_busy) return;
    final ps = ref.read(pricesStateProvider).value ?? const PricesState();
    final pieces = [..._pieces];
    if (_weight.text.trim().isNotEmpty) {
      final r = validateSale(
        date: _date, karat: _karat, priceText: _price.text, weightText: _weight.text, feeText: _fee.text,
        payLines: const [PayLineDraft(amountText: '1')], rateText: '1', defaultRate: 1,
        note: _note.text, customerId: null, owedText: '', feeUsd: _feeUsd,
      );
      if (r.error != null) {
        setState(() => _err = r.error!);
        return;
      }
      final v = r.values!;
      pieces.add(BasketPiece(karat: v.karat, price: v.price, weight: v.weight, fee: v.fee, note: v.note));
    }
    final pay = readPayments(_drafts, _rate.text, _defRate(_date) ?? ps.fx?.sell ?? 1);
    if (!pay.sum.isFinite) {
      setState(() => _err = pay.error ?? 'أدخل المبلغ المستلم');
      return;
    }
    final cid = (_customerId == null || _customerId!.isEmpty) ? null : _customerId;
    final owedRaw = _owed.text.trim();
    final owed = (cid == null || owedRaw.isEmpty) ? 0.0 : parseNum(owedRaw);
    if (!(owed.isFinite && owed >= 0)) {
      setState(() => _err = 'المبلغ المتبقي غير صحيح');
      return;
    }
    final split = splitBasket(pieces, pay.lines, pay.sum, owed);
    setState(() {
      _busy = true;
      _err = '';
    });
    final repo = ref.read(salesRepoProvider);
    final saved = <Sale>[];
    try {
      for (var i = 0; i < pieces.length; i++) {
        final p = pieces[i];
        final sale = Sale(
          id: newId(),
          date: _date,
          karat: p.karat,
          price: p.price,
          weight: p.weight,
          receivedUsd: split[i].received,
          fee: p.fee,
          note: p.note,
          customerId: cid,
          debtUsd: split[i].owed,
          payments: split[i].payments,
          rate: pay.rate,
        );
        await repo.add(sale);
        saved.add(sale);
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
    ref.read(selDateProvider.notifier).set(_date);
    ref.read(saleModeProvider.notifier).set(SaleMode.day);
    _draftIssued();
    showToast(context, _draft == null ? 'تم حفظ ${saved.length} قطع ✓' : 'تم تحويل المسودة إلى فاتورة ✓');
    ref.read(lastBasketProvider.notifier).set(saved);
    ref.read(saleFormProvider.notifier).close();
  }

  Future<void> _save() async {
    if (_pieces.isNotEmpty && _editing == null) return _saveBasket();
    if (refuseHiddenWrite(context)) return;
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
      feeUsd: _feeUsd,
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
    final id = old?.id ?? newId();
    try {
      if (old == null) {
        await repo.add(
          Sale(
            id: id,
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
    _draftIssued();
    if (_draft == null) {
      showToast(context, 'تم الحفظ ✓');
    } else {
      // Its card opens on the list, with «إرسال الفاتورة» ready.
      if (ref.read(openSaleCardProvider) != id) ref.read(openSaleCardProvider.notifier).toggle(id);
      showToast(context, 'تم تحويل المسودة إلى فاتورة ✓');
    }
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
    return GCard(
      semanticsLabel: 'نموذج البيع',
      title: _draft != null
          ? (_draftOnly ? 'تعديل المسودة' : 'تحويل المسودة إلى فاتورة')
          : (_editing == null ? 'بيع جديد' : 'تعديل عملية'),
      trailing: isShowcase(context) && !isDesktopLayout(context)
          ? CloseX(onPressed: () => ref.read(saleFormProvider.notifier).close())
          : null,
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
                  PayLineRow(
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
            label: _feeUsd ? 'أجرة الورشة لكل غرام (\$) — اختياري' : 'أجرة الورشة لكل غرام (غ دهب) — اختياري',
            below: ValueListenableBuilder(
              valueListenable: _tick,
              builder: (_, _, _) => LiveText(_preview().feeNote),
            ),
            child: Row(
              children: [
                Expanded(
                  child: AppInput(
                    controller: _fee,
                    numeric: true,
                    hint: _feeUsd ? '5' : '0.085',
                    semanticsLabel: 'أجرة الورشة لكل غرام',
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 112,
                  child: SegControl<bool>(
                    options: const [(false, 'غ'), (true, '\$')],
                    selected: _feeUsd,
                    onChanged: _setFeeUsd,
                    margin: EdgeInsets.zero,
                    semanticsLabel: 'وحدة أجرة الورشة',
                  ),
                ),
              ],
            ),
          ),
          Field(
            label: 'اسم / وصف القطعة (اختياري)',
            child: AppInput(controller: _note, semanticsLabel: 'اسم أو وصف القطعة'),
          ),
          if (_editing == null) ...[
            for (var i = 0; i < _pieces.length; i++) _PieceRow(index: i + 1, piece: _pieces[i], onRemove: () => setState(() => _pieces.removeAt(i))),
            PillButton(
              label: '+ إضافة قطعة أخرى لنفس الزبون',
              key: const ValueKey('saleAddPiece'),
              kind: BtnKind.ghost,
              small: true,
              onPressed: _busy ? null : _addPiece,
            ),
            if (_pieces.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SmallText('الدفعات والمبلغ المتبقي للسلة كلها، وبتنقسم على القطع حسب قيمة كل قطعة.', size: 12),
              ),
            const SizedBox(height: 10),
          ],
          TwoCols(
            Field(
              label: 'الزبون (اختياري)',
              child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
            ),
            Visibility(
              visible: _customerId != null,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Field(
                label: 'المبلغ المتبقي \$',
                child: AppInput(controller: _owed, numeric: true, hint: '0', semanticsLabel: 'المبلغ المتبقي بالدولار'),
              ),
            ),
          ),
          if (_pieces.isEmpty)
            ValueListenableBuilder(valueListenable: _tick, builder: (_, _, _) => _Results(preview: _preview(), dayRate: _dayRate()))
          else
            ValueListenableBuilder(
              valueListenable: _tick,
              builder: (_, _, _) {
                final w = parseNum(_weight.text);
                final n = _pieces.length + (w.isFinite && w > 0 ? 1 : 0);
                final total = _pieces.fold<double>(0, (a, p) => a + p.weight) + (w.isFinite && w > 0 ? w : 0);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Kv('مجموع السلة', '$n قطع · ${fw(total)} غ'),
                );
              },
            ),
          ErrText(_err),
          TwoCols(
            _draftOnly
                ? PillButton(label: 'حفظ المسودة', key: const ValueKey('saleSaveDraft'), onPressed: _busy ? null : _saveDraft)
                : PillButton(label: _draft == null ? 'حفظ' : 'إصدار الفاتورة', onPressed: _busy ? null : _save),
            PillButton(
              label: 'إلغاء',
              kind: BtnKind.ghost,
              onPressed: () => ref.read(saleFormProvider.notifier).close(),
            ),
          ),
          if (_editing == null && !_draftOnly && ref.watch(draftsEnabledProvider)) ...[
            const SizedBox(height: 8),
            PillButton(
              label: 'حفظ كمسودة',
              key: const ValueKey('saleSaveDraft'),
              kind: BtnKind.ghost,
              onPressed: _busy ? null : _saveDraft,
            ),
          ],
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
      feeUsd: _feeUsd,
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

/// One payment row: method · currency · amount · × (also used by the debt payment sheet).
class PayLineRow extends StatelessWidget {
  const PayLineRow({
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
                    onChanged: (m) {
                      onChanged(line.copyWith(method: m));
                      final qr = ProviderScope.containerOf(context, listen: false).read(shopConfigProvider).shamcashQrAsset;
                      if (m == PayMethod.shamcash && line.method != PayMethod.shamcash && qr != null) {
                        showShamCashQr(context, qr);
                      }
                    },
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

class _PieceRow extends StatelessWidget {
  const _PieceRow({required this.index, required this.piece, required this.onRemove});
  final int index;
  final BasketPiece piece;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'القطعة $index${piece.note.isEmpty ? '' : ' · ${piece.note}'} · عيار ${piece.karat} · ${fw(piece.weight)} غ · ${f2(piece.price)} \$',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          IconButton(onPressed: onRemove, icon: const Icon(Icons.close, size: 18), tooltip: 'حذف القطعة'),
        ],
      ),
    );
  }
}
