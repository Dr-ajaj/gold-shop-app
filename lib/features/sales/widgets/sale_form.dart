/// «بيع جديد» / «تعديل عملية» form card (openForm / liveForm / saveForm).
library;

import 'package:gold_shop_app/features/sales/voice/voice_parse.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:gold_shop_app/features/pieces/piece_code.dart' show TagData;
import 'package:gold_shop_app/features/pieces/piece_name_field.dart';
import 'package:gold_shop_app/features/pieces/piece_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/lira_text.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../entry_guard.dart';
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

  /// «حساب العرض»: the agreed total and the euro rate; what is left on the
  /// customer follows from them (see [_settle]).
  final _total = TextEditingController();
  final _eur = TextEditingController(text: jsNum(LocalCur.sarPerEur));
  bool _totalAuto = true;
  String? _customerId;
  List<PayLineDraft> _lines = [PayLineDraft(currency: LocalCur.payCurrency)];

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

  /// «المعروضات»: shown piece behind each entry of [_pieces] (null = typed by
  /// hand) and behind the fields now.
  final List<ShopPiece?> _shown = [];
  ShopPiece? _picked;

  /// Amount written by [_fillPayment]; replaced only while left untouched.
  String _autoPaid = '';
  String _autoTotal = '';

  /// Bumped on every edit so only the live parts rebuild.
  final _tick = ValueNotifier<int>(0);

  // Where drafts exist: a new sale or an open draft that is closed without saving is
  // kept as a draft by itself. Captured early: `ref` is gone in [dispose].
  SaleDraftsNotifier? _autoDrafts;
  ScaffoldMessengerState? _messenger;
  bool _saved = false; // saved as a sale or as a draft already
  String? _opened; // what the form held when it opened
  /// Display units per USD the money fields are typed in (the form closes when
  /// the currency changes, so it stays right for its whole life).
  final double _unit = LocalCur.value(1);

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
    _karat = s?.karat ?? widget.request.voice?.karat ?? ref.read(selKaratProvider);
    _priceAuto = s == null;
    final d = _draft;
    if (d != null) {
      _loadDraft(d, today);
    } else if (s != null) {
      _price.text = LocalCur.input(s.price);
      _weight.text = jsNum(s.weight);
      _rate.text = jsNum(s.rate ?? _defRate(s.date) ?? 0);
      // The change line is worked out again from the total.
      final kept = LocalCur.showcase ? s.lines.where((l) => !l.isChange) : s.lines;
      _setLines(kept.map(PayLineDraft.fromLine).toList());
      final eur = s.lines.where((l) => l.currency == Currency.eur).firstOrNull?.perUsd;
      if (eur != null) _eur.text = jsNum((LocalCur.sarPerUsd / eur * 1000).round() / 1000);
      _setTotal(s.receivedUsd + s.debtUsd);
      _fee.text = s.fee > 0 ? jsNum(s.fee) : '';
      _note.text = s.note;
      _customerId = s.customerId;
    } else {
      final r = _defRate(_date);
      _rate.text = r == null ? '' : jsNum(r);
      _setLines([PayLineDraft(currency: LocalCur.payCurrency)]);
      _fee.text = _lastFee();
      _customerId = widget.request.customerId;
      _autoPrice();
      final v = widget.request.voice;
      if (v != null) _fillFromVoice(v);
    }
    for (final c in [_price, _weight, _rate, _fee, _owed, _eur]) {
      c.addListener(_bump);
    }
    _syncTotal();
    if (s != null && s.customerId != null && s.debtUsd > 0) {
      // Prefill the debt once the debts stream answers (empty when paid).
      _prefillOwed(s);
    }
    if (s == null && ref.read(draftsEnabledProvider)) {
      _autoDrafts = ref.read(saleDraftsProvider.notifier);
      _opened = _typed();
    }
  }

  /// What was said to the mic. Anything not understood stays empty.
  void _fillFromVoice(VoiceSale v) {
    if (v.weight != null) _weight.text = jsNum(v.weight!);
    if (v.name.isNotEmpty) _note.text = v.name;
    final allowed = LocalCur.saudi ? const {Currency.sar, Currency.usd, Currency.eur} : const {Currency.usd, Currency.syp};
    final said = v.currency;
    final currency = said != null && allowed.contains(said) ? said : LocalCur.payCurrency;
    final amount = v.amount;
    if (amount != null) _setLines([PayLineDraft(currency: currency, amountText: jsNum(amount))]);
    _customerId ??= voiceCustomer(v.customer, [
      for (final c in ref.read(customersProvider).value ?? const <Customer>[]) (c.id, c.name),
    ]);
  }

  void _loadDraft(SaleDraft d, String today) {
    _dateAuto = d.dateAuto;
    _date = d.dateAuto ? today : d.date;
    _karat = d.karat;
    // Money typed in another display currency is converted to today's.
    String money(String t) {
      final v = parseNum(t);
      return d.unit == _unit || !v.isFinite ? t : LocalCur.input(v / d.unit);
    }

    _price.text = money(d.priceText);
    _total.text = money(d.totalText);
    _totalAuto = d.totalAuto;
    if (d.eurText.isNotEmpty) _eur.text = d.eurText;
    _weight.text = d.weightText;
    _rate.text = d.rateText;
    _setLines(d.lines);
    _fee.text = d.feeUsd ? money(d.feeText) : d.feeText;
    _feeUsd = d.feeUsd;
    _note.text = d.note;
    _owed.text = money(d.owedText);
    _customerId = d.customerId;
    _pieces.addAll(d.pieces);
    _shown.addAll([for (var i = 0; i < d.pieces.length; i++) i < d.shown.length ? d.shown[i] : null]);
    _picked = d.picked;
    _priceAuto = d.priceAuto;
    _autoPrice(); // today's price, unless it was typed by hand
    if (!d.priceAuto) _priceHint = tr('سعر يدوي');
  }

  /// What the user typed or picked (not what the app fills in by itself).
  String _typed() => [
    if (!_dateAuto) _date,
    if (!_priceAuto) _price.text,
    _weight.text,
    _fee.text,
    _note.text,
    _owed.text,
    if (!_totalAuto) _total.text,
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
      totalText: _total.text,
      totalAuto: _totalAuto,
      eurText: _eur.text,
      unit: _unit,
      customerId: _customerId,
      lines: _drafts,
      pieces: List.of(_pieces),
      shown: List.of(_shown),
      picked: _picked,
    );

  /// Called from [dispose], so the list is changed right after this frame.
  void _autoSave() {
    final drafts = _autoDrafts;
    if (drafts == null || _saved || _typed() == _opened) return;
    final d = _snapshot();
    if (!d.hasContent) return;
    final messenger = _messenger;
    Future.microtask(() async {
      if (!drafts.alive) return; // the showcase itself was closed
      try {
        await drafts.save(d);
      } on DataException {
        return; // saving is not allowed now
      }
      if (messenger != null && messenger.mounted) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(tr('تم حفظ المسودة تلقائيًا ✓'), textAlign: TextAlign.center),
              duration: Duration(milliseconds: 2200),
              shape: StadiumBorder(),
            ),
          );
      }
    });
  }

  Future<void> _saveDraft() async {
    if (_busy) return;
    final d = _snapshot();
    if (!d.hasContent) {
      setState(() => _err = tr('أدخل وزن القطعة أو وصفها أو اختر العميل لحفظ المسودة'));
      return;
    }
    _saved = true;
    try {
      await ref.read(saleDraftsProvider.notifier).save(d);
    } on DataException catch (e) {
      _saved = false;
      if (mounted) setState(() => _err = e.messageAr);
      return;
    }
    if (!mounted) return;
    showToast(context, tr('تم حفظ المسودة ✓'));
    ref.read(saleFormProvider.notifier).close();
  }

  /// The draft became a real sale: it leaves the drafts list.
  void _draftIssued() {
    _saved = true;
    final d = _draft;
    // The sale is saved: a draft that can't be removed now is no failure.
    if (d != null) unawaited(ref.read(saleDraftsProvider.notifier).remove(d.id).catchError((_) {}, test: (e) => e is DataException));
  }

  Future<void> _prefillOwed(Sale s) async {
    List<Debt>? debts;
    try {
      debts = await ref.read(customerDebtsProvider(s.customerId!).future);
    } catch (_) {}
    if (!mounted) return;
    final d = debts?.where((x) => x.saleId == s.id).firstOrNull;
    final owed = d == null ? s.debtUsd : (d.isPaid ? 0.0 : d.amountUsd);
    if (LocalCur.showcase) {
      _setTotal(s.receivedUsd + owed);
      _bump();
    } else if (owed > 0) {
      _owed.text = jsNum(owed);
    }
  }

  void _bump() {
    _syncTotal();
    _tick.value++;
  }

  // ---- total / paid / remaining («حساب العرض») ----

  /// Units per USD of the currencies typed in the payment lines.
  Map<Currency, double> get _perUsd => {Currency.sar: LocalCur.sarPerUsd, Currency.eur: LocalCur.sarPerUsd / parseNum(_eur.text)};

  void _setTotal(double usd) {
    _total.text = LocalCur.input(usd);
    _totalAuto = false;
  }

  /// Keeps the total at the pieces' value until it is typed.
  void _syncTotal() {
    if (!LocalCur.showcase || !_totalAuto) return;
    final t = _settle().total;
    final v = t > 0 ? LocalCur.input(t) : '';
    if (_total.text != v) _total.text = v;
  }

  Settlement _settle() {
    final p = LocalCur.parse(_price.text), w = parseNum(_weight.text);
    final f = feeToGrams(parseNum(_fee.text), parseNum(_price.text), _feeUsd);
    var value = _pieces.fold<double>(0, (a, x) => a + x.value);
    if (p > 0 && w > 0) value += p * w * (1 + (f.isFinite && f > 0 ? f : 0));
    final paid = readPayments(_drafts, _rate.text, _defRate(_date) ?? 1, perUsd: _perUsd).sum;
    final typed = _totalAuto ? null : LocalCur.parse(_total.text);
    return settle(piecesValue: value, paid: paid, typedTotal: typed != null && typed.isFinite ? typed : null);
  }

  /// The lines to save: the typed ones, plus the change given back.
  List<PayLineDraft> _finalLines() {
    final lines = _drafts;
    if (!LocalCur.showcase) return lines;
    final back = _settle().change;
    if (back <= 0) return lines;
    return lines..add(PayLineDraft.fromLine(LocalCur.cashLine(back, method: PayMethod.change)));
  }

  /// Remaining amount for the form logic (USD text there, typed text here).
  String _owedText() {
    if (!LocalCur.showcase) return _owed.text;
    final v = _settle().remaining;
    return v > 0 ? '$v' : '';
  }

  /// An owed amount needs a customer to be kept on.
  String? _owedError() => LocalCur.showcase && _settle().remaining > 0 && (_customerId ?? '').isEmpty
      ? tr('اختر العميل لتسجيل المبلغ المتبقي عليه، أو عدّل المبلغ الإجمالي')
      : null;

  String get _priceUsd => LocalCur.usdText(_price.text);
  String get _feeText => _feeUsd ? LocalCur.usdText(_fee.text) : _fee.text;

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
    for (final c in [_price, _weight, _rate, _fee, _note, _owed, _total, _eur, ..._amounts]) {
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
    _price.text = p == null ? '' : LocalCur.input(p);
    _price.addListener(_bump);
    _priceHint = '';
    _bump();
  }

  void _setKarat(int k) => setState(() {
    _karat = k;
    _priceAuto = true;
    _autoPrice();
    if (_picked != null) _fillPayment();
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
      ..add(PayLineDraft(method: change ? PayMethod.change : PayMethod.cash, currency: LocalCur.payCurrency));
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

  /// Fills the fields from a piece of «المعروضات»; all stay editable.
  void _pickPiece(ShopPiece p) {
    setState(() {
      _picked = p;
      _karat = p.karat;
      _priceAuto = true;
      _autoPrice();
      _weight.text = jsNum(p.weight);
      _note.text = p.name;
      _err = '';
    });
    _fillPayment();
  }

  /// Karat and weight written on a tag whose piece is not on display.
  void _fillTag(TagData d) {
    setState(() {
      _picked = null;
      _karat = d.karat ?? _karat;
      _priceAuto = true;
      _autoPrice();
      if (d.weight != null) _weight.text = jsNum(d.weight!);
      if (d.name != null) _note.text = d.name!;
      _err = '';
    });
    _bump();
  }

  /// Writes the price of the chosen pieces as the payment (and, in «حساب
  /// العرض», as the agreed total), unless the cashier typed their own, split
  /// the payment, or part of the basket has no known price.
  void _fillPayment() {
    if (_shown.every((p) => p == null) && _picked == null && _autoPaid.isEmpty && _autoTotal.isEmpty) return;
    final w = parseNum(_weight.text);
    final current = _picked == null || !(w > 0) ? null : _picked!.copyWith(karat: _karat, weight: w);
    final chosen = [..._shown, if (_picked != null || _weight.text.trim().isNotEmpty) current];
    double? total = chosen.isEmpty ? null : 0;
    for (final p in chosen) {
      final usd = p == null ? null : ref.read(piecePriceProvider(p));
      if (usd == null) {
        total = null;
        break;
      }
      total = total! + usd;
    }
    String text(double? units) => total == null || units == null ? '' : jsNum((total * units * 100).round() / 100);
    if (LocalCur.showcase && (_totalAuto || _total.text == _autoTotal)) {
      if (total == null) {
        _totalAuto = true;
        _autoTotal = '';
      } else {
        _setTotal(total);
        _autoTotal = _total.text;
      }
    }
    if (_lines.length == 1) {
      final cur = _lines.first.currency;
      final paid = _amounts.first.text.trim();
      if (paid.isEmpty || paid == _autoPaid) {
        _autoPaid = text(cur == Currency.usd ? 1 : _perUsd[cur]);
        _amounts.first.text = _autoPaid;
      }
    }
    _bump();
  }

  /// Takes a sold piece off «المعروضات». The sale is already saved, so a
  /// failure here must not look like a failed sale.
  Future<void> _markSold(ShopPiece? p, String saleId) async {
    if (p == null) return;
    try {
      await ref.read(piecesRepoProvider)?.markSold(p.id, saleId);
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  /// Validates the piece now in the fields, adds it to the basket and empties
  /// weight + name for the next one (karat, price, fee stay).
  void _addPiece() {
    final r = validateSale(
      date: _date,
      karat: _karat,
      priceText: _priceUsd,
      weightText: _weight.text,
      feeText: _feeText,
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
      _shown.add(_picked);
      _picked = null;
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
    final shown = [..._shown];
    if (_weight.text.trim().isNotEmpty) {
      final r = validateSale(
        date: _date, karat: _karat, priceText: _priceUsd, weightText: _weight.text, feeText: _feeText,
        payLines: const [PayLineDraft(amountText: '1')], rateText: '1', defaultRate: 1,
        note: _note.text, customerId: null, owedText: '', feeUsd: _feeUsd,
      );
      if (r.error != null) {
        setState(() => _err = r.error!);
        return;
      }
      final v = r.values!;
      pieces.add(BasketPiece(karat: v.karat, price: v.price, weight: v.weight, fee: v.fee, note: v.note));
      shown.add(_picked);
    }
    final pay = readPayments(_finalLines(), _rate.text, _defRate(_date) ?? ps.fx?.sell ?? 1, perUsd: _perUsd);
    if (!pay.sum.isFinite) {
      setState(() => _err = pay.error ?? tr('أدخل المبلغ المستلم'));
      return;
    }
    final cid = (_customerId == null || _customerId!.isEmpty) ? null : _customerId;
    final owedErr = _owedError();
    if (owedErr != null) {
      setState(() => _err = owedErr);
      return;
    }
    final owedRaw = _owedText().trim();
    final owed = (cid == null || owedRaw.isEmpty) ? 0.0 : parseNum(owedRaw);
    if (!(owed.isFinite && owed >= 0)) {
      setState(() => _err = tr('المبلغ المتبقي غير صحيح'));
      return;
    }
    final sure = await confirmEntry(context, ref, date: _date, pieces: [for (final p in pieces) (karat: p.karat, price: p.price, weight: p.weight)], history: salesWeights(ref));
    if (!mounted || !sure) return;
    final split = splitBasket(pieces, pay.lines, pay.sum, owed);
    setState(() {
      _busy = true;
      _err = '';
    });
    final saved = <Sale>[];
    try {
      for (var i = 0; i < pieces.length; i++) {
        final p = pieces[i];
        saved.add(Sale(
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
        ));
      }
      await ref.read(salesRepoProvider).addAll(saved);
      for (var i = 0; i < saved.length; i++) {
        await _markSold(shown[i], saved[i].id);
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
    showToast(context, _draft == null ? tr('تم حفظ {0} قطع ✓', [saved.length]) : tr('تم تحويل المسودة إلى فاتورة ✓'));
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
      priceText: _priceUsd,
      weightText: _weight.text,
      feeText: _feeText,
      payLines: _finalLines(),
      perUsd: _perUsd,
      rateText: _rate.text,
      defaultRate: _defRate(_date) ?? ps.fx?.sell ?? 1,
      note: _note.text,
      customerId: _customerId,
      owedText: _owedText(),
      feeUsd: _feeUsd,
    );
    final err = r.error ?? _owedError();
    if (err != null) {
      setState(() => _err = err);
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
        title: tr('عملية مكررة؟'),
        message: tx('توجد عملية محفوظة بنفس التاريخ والوزن والمبلغ والسعر${dup.note.isNotEmpty ? ' (${dup.note})' : ''}. هل تريد حفظها مرة أخرى؟', tr('توجد عملية محفوظة بنفس التاريخ والوزن والمبلغ والسعر{0}. هل تريد حفظها مرة أخرى؟', [dup.note.isNotEmpty ? ' (${dup.note})' : ''])),
        okText: tx('احفظها', 'حفظ'),
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _err = tx('لم تُحفظ — العملية مكررة', 'لم يتم الحفظ — العملية مكررة'));
        return;
      }
    }
    if (_editing == null || _editing!.price != v.price || _editing!.weight != v.weight || _editing!.karat != v.karat) {
      final ok = await confirmEntry(context, ref, date: v.date, pieces: [(karat: v.karat, price: v.price, weight: v.weight)], history: salesWeights(ref));
      if (!mounted || !ok) return;
    }
    // An already-paid debt stays as it is when the field is left empty.
    var debtUsd = v.owed;
    final old = _editing;
    if (old != null && v.customerId == old.customerId && _owedText().trim().isEmpty && old.debtUsd > 0) {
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
        final sale = await repo.add(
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
        await _markSold(_picked, sale.id);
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
      showToast(context, tr('تم الحفظ ✓'));
    } else {
      // Its card opens on the list, with «إرسال الفاتورة» ready.
      if (ref.read(openSaleCardProvider) != id) ref.read(openSaleCardProvider.notifier).toggle(id);
      showToast(context, tr('تم تحويل المسودة إلى فاتورة ✓'));
    }
    ref.read(saleFormProvider.notifier).close();
  }

  @override
  Widget build(BuildContext context) {
    // A karat picked in the prices card fills a new sale (prototype behaviour).
    ref.listen(selKaratProvider, (_, k) {
      if (_editing == null) _setKarat(k);
    });
    ref.listen(displayCurrencyProvider, (_, _) {
      // Amounts typed in the old currency would be read as the new one.
      if (LocalCur.showcase) ref.read(saleFormProvider.notifier).close();
    });
    ref.listen(pricesStateProvider.select((s) => s.value?.gold), (_, _) {
      if (_editing == null && _priceAuto) setState(_autoPrice);
    });
    return GCard(
      semanticsLabel: tr('نموذج البيع'),
      title: _draft != null
          ? (_draftOnly ? tr('تعديل المسودة') : tr('تحويل المسودة إلى فاتورة'))
          : (_editing == null ? tr('بيع جديد') : tr('تعديل عملية')),
      trailing: isSaudiMode(context) && !isDesktopLayout(context)
          ? CloseX(onPressed: () => ref.read(saleFormProvider.notifier).close())
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.request.voice case final VoiceSale v)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Icon(Icons.mic_rounded, size: 18, color: context.shop.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr('ما سمعته: «{0}»', [v.heard]), style: TextStyle(fontSize: 12, color: context.shop.label))),
                ],
              ),
            ),
          TwoCols(
            Field(
              label: tr('اليوم'),
              child: ReadOnlyBox(dayNameAr(_date), numeric: false, semanticsLabel: tr('اليوم')),
            ),
            Field(
              label: tr('التاريخ'),
              child: PickerBox(
                text: _date,
                onTap: _pickDate,
                icon: Icons.calendar_today_outlined,
                semanticsLabel: tr('التاريخ'),
              ),
            ),
          ),
          TwoCols(
            Field(
              label: tr('العيار'),
              child: SelectBox<int>(
                value: _karat,
                items: [for (final k in formKarats) (k, '$k')],
                onChanged: _setKarat,
                numeric: true,
                semanticsLabel: tr('العيار'),
              ),
            ),
            Field(
              label: tx('سعر الغرام ${LocalCur.sym}', tr('سعر الجرام {0}', [LocalCur.sym])),
              child: AppInput(
                controller: _price,
                numeric: true,
                semanticsLabel: tx('سعر الغرام ${LocalCur.nameAr}', tr('سعر الجرام {0}', [LocalCur.nameAr])),
                onChanged: (_) => setState(() {
                  _priceAuto = false;
                  _priceHint = tr('سعر يدوي');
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
            label: tx('وزن القطعة (غ)', 'وزن القطعة (جم)'),
            below: ValueListenableBuilder(
              valueListenable: _tick,
              builder: (_, _, _) {
                final w = parseNum(_weight.text);
                return LiveText(w.isFinite && w > 0 ? weightWords(w) : '', key: const ValueKey('saleFormWeightReading'));
              },
            ),
            child: AppInput(controller: _weight, numeric: true, semanticsLabel: tx('وزن القطعة بالغرام', 'وزن القطعة بالجرام'), onChanged: (_) => _fillPayment()),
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
                    focus: _amountFocus[i],
                    onChanged: (l) => _setLine(i, l),
                    onRemove: () => _removeLine(i),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: LocalCur.showcase
                      ? PillButton(label: tr('+ دفعة'), kind: BtnKind.ghost, small: true, onPressed: _addLine)
                      : TwoCols(
                    PillButton(label: tr('+ دفعة'), kind: BtnKind.ghost, small: true, onPressed: _addLine),
                    PillButton(
                      label: tr('+ الباقي للزبون'),
                      kind: BtnKind.ghost,
                      small: true,
                      onPressed: () => _addLine(change: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (LocalCur.showcase) ...[
            if (_lines.any((l) => l.currency == Currency.eur))
              Field(
                label: tr('سعر صرف اليورو (ر.س / €)'),
                child: AppInput(key: const ValueKey('saleEurRate'), controller: _eur, numeric: true, semanticsLabel: tr('سعر صرف اليورو بالريال')),
              ),
            if (_lines.any((l) => l.currency == Currency.syp))
              Field(
                label: tr('سعر السوق (ل.س جديدة / \$)'),
                child: AppInput(controller: _rate, numeric: true, semanticsLabel: tr('سعر السوق ليرة جديدة لكل دولار')),
              ),
            TwoCols(
              Field(
                label: tr('المبلغ الإجمالي {0}', [LocalCur.sym]),
                child: AppInput(
                  key: const ValueKey('saleTotal'),
                  controller: _total,
                  numeric: true,
                  semanticsLabel: tr('المبلغ الإجمالي {0}', [LocalCur.nameAr]),
                  onChanged: (t) {
                    _totalAuto = t.trim().isEmpty;
                    _tick.value++;
                  },
                ),
              ),
              Field(label: tr('المبلغ المستلم {0}', [LocalCur.sym]), child: _receivedBox()),
            ),
            ValueListenableBuilder(valueListenable: _tick, builder: (_, _, _) => _SettleBox(_settle())),
          ] else
          TwoCols(
            Field(
              label: tr('سعر السوق (ل.س جديدة / \$)'),
              child: AppInput(controller: _rate, numeric: true, semanticsLabel: tr('سعر السوق ليرة جديدة لكل دولار')),
            ),
            Field(
              label: tr('المبلغ المستلم \$'),
              child: _receivedBox(),
            ),
          ),
          Field(
            label: _feeUsd ? tx('أجرة الورشة لكل غرام (${LocalCur.sym}) — اختياري', tr('أجرة الورشة لكل جرام ({0}) — اختياري', [LocalCur.sym])) : tx('أجرة الورشة لكل غرام (غ ذهب) — اختياري', 'أجرة الورشة لكل جرام (جم ذهب) — اختياري'),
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
                    semanticsLabel: tx('أجرة الورشة لكل غرام', 'أجرة الورشة لكل جرام'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 112,
                  child: SegControl<bool>(
                    options: [(false, tx('غ', 'جم')), (true, LocalCur.sym)],
                    selected: _feeUsd,
                    onChanged: _setFeeUsd,
                    margin: EdgeInsets.zero,
                    semanticsLabel: tr('وحدة أجرة الورشة'),
                  ),
                ),
              ],
            ),
          ),
          Field(
            label: tr('اسم / وصف القطعة (اختياري)'),
            child: _editing == null && ref.watch(piecesRepoProvider) != null
                ? PieceNameField(
                    controller: _note,
                    selected: _picked,
                    taken: {for (final p in _shown) ?p?.id},
                    onPick: _pickPiece,
                    onTag: _fillTag,
                    onClear: () => setState(() => _picked = null),
                  )
                : AppInput(controller: _note, semanticsLabel: tr('اسم أو وصف القطعة')),
          ),
          if (_editing == null) ...[
            for (var i = 0; i < _pieces.length; i++) _PieceRow(index: i + 1, piece: _pieces[i], onRemove: () {
              setState(() {
                _pieces.removeAt(i);
                _shown.removeAt(i);
              });
              _fillPayment();
              _bump();
            }),
            PillButton(
              label: tx('+ إضافة قطعة أخرى لنفس الزبون', '+ إضافة قطعة أخرى للعميل نفسه'),
              key: const ValueKey('saleAddPiece'),
              kind: BtnKind.ghost,
              small: true,
              onPressed: _busy ? null : _addPiece,
            ),
            if (_pieces.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SmallText(tx('الدفعات والمبلغ المتبقي للسلة كلها، وتُوزَّع على القطع حسب قيمة كل قطعة.', 'الدفعات والمبلغ المتبقي للسلة كاملة، ويتم توزيعها على القطع حسب قيمة كل قطعة.'), size: 12),
              ),
            const SizedBox(height: 10),
          ],
          if (LocalCur.showcase)
            Field(
              label: tr('العميل (اختياري)'),
              child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
            )
          else
          TwoCols(
            Field(
              label: tx('الزبون (اختياري)', 'العميل (اختياري)'),
              child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
            ),
            Visibility(
              visible: _customerId != null,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Field(
                label: tr('المبلغ المتبقي \$'),
                child: AppInput(controller: _owed, numeric: true, hint: '0', semanticsLabel: tr('المبلغ المتبقي بالدولار')),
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
                  child: Kv(tr('مجموع السلة'), tx('$n قطع · ${fw(total)} غ', tr('{0} قطع · {1} جم', [n, fw(total)]))),
                );
              },
            ),
          ErrText(_err),
          TwoCols(
            _draftOnly
                ? PillButton(label: tr('حفظ المسودة'), key: const ValueKey('saleSaveDraft'), onPressed: _busy ? null : _saveDraft)
                : PillButton(label: _draft == null ? tr('حفظ') : tr('إصدار الفاتورة'), onPressed: _busy ? null : _save),
            PillButton(
              label: tr('إلغاء'),
              kind: BtnKind.ghost,
              onPressed: () => ref.read(saleFormProvider.notifier).close(),
            ),
          ),
          if (_editing == null && !_draftOnly && ref.watch(draftsEnabledProvider)) ...[
            const SizedBox(height: 8),
            PillButton(
              label: tr('حفظ كمسودة'),
              key: const ValueKey('saleSaveDraft'),
              kind: BtnKind.ghost,
              onPressed: _busy ? null : _saveDraft,
            ),
          ],
        ],
      ),
    );
  }

  Widget _receivedBox() => ValueListenableBuilder(
    valueListenable: _tick,
    builder: (_, _, _) => ReadOnlyBox(_preview().receivedText, semanticsLabel: tr('المبلغ المستلم {0}', [LocalCur.nameAr])),
  );

  SaleFormPreview _preview() {
    final ps = ref.read(pricesStateProvider).value ?? const PricesState();
    return previewSale(
      priceText: _priceUsd,
      weightText: _weight.text,
      feeText: _feeText,
      payLines: _finalLines(),
      perUsd: _perUsd,
      rateText: _rate.text,
      defaultRate: _defRate(_date) ?? ps.fx?.sell ?? 1,
      dayRate: LocalCur.saudi ? null : _dayRate(),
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
            SmallText(tr('ستظهر النتيجة بعد تعبئة السعر والوزن والدفعات')),
            if (preview.payError != null) Text(preview.payError!, style: TextStyle(fontSize: 13, color: c.danger)),
          ],
        ),
      );
    }
    return ResultBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Kv(tx('قيمة الدهب ${LocalCur.sym}', tr('قيمة الذهب {0}', [LocalCur.sym])), LocalCur.n2(k.base)),
          Kv(tr('الربح الإجمالي {0}', [LocalCur.sym]), LocalCur.n2(k.grossUSD)),
          Kv(tx('سعر بيع الغرام ${LocalCur.sym} (شامل الأجور)', tr('سعر بيع الجرام {0} (شامل الأجور)', [LocalCur.sym])), LocalCur.n4(k.sellPerGram)),
          Kv(tx('أجور الغرام ${LocalCur.sym}', tr('أجور الجرام {0}', [LocalCur.sym])), LocalCur.n4(k.markupPerGram)),
          Kv(tx('الربح الإجمالي (غ)', 'الربح الإجمالي (جم)'), f4(k.grossGrams)),
          if (preview.hasFee) Kv(tx('أجور الورشة الإجمالية (غ)', 'أجور الورشة الإجمالية (جم)'), '- ${f4(k.feeGrams)}'),
          HeroBox(
            label: tx('صافي الربح (غرام)', 'صافي الربح (جرام)'),
            child: Semantics(label: tr('صافي الربح'), child: NetText(k.net, key: const ValueKey('saleFormNet'))),
          ),
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              paymentsText(preview.pay.lines, preview.pay.rate, mode, withTotal: true, money: LocalCur.money),
              key: const ValueKey('saleFormPayBreakdown'),
              style: TextStyle(fontSize: 13, color: c.value, height: 1.7),
            ),
          ),
          if (dayRate != null && preview.receivedSyp != null)
            Kv(tr('المستلم بالليرة الجديدة'), liraText(preview.pay.sum * dayRate!, mode), numeric: false),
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
  Widget build(BuildContext context) => HomeShop.saudi && !LocalCur.saudi
      ? LayoutBuilder(builder: (context, box) => _build(context, box.maxWidth))
      : _build(context, null);

  Widget _build(BuildContext context, double? room) {
    final c = context.shop;
    final row = Row(
        children: [
          _methodBox(
            room,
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
                    items: LocalCur.saudi
                        ? [for (final m in saudiPayMethods) (m, m.labelAr), (_group(line.method) ?? otherPayMethods.first, tr('أخرى'))]
                        : [for (final m in [PayMethod.cash, PayMethod.shamcash, PayMethod.card]) (m, m.labelAr)],
                    onChanged: (m) {
                      onChanged(line.copyWith(method: m));
                      // The shop's code (its own picture, or the one added in the app).
                      if (m == PayMethod.shamcash && line.method != PayMethod.shamcash) unawaited(openShamCashQr(context));
                    },
                    semanticsLabel: tr('طريقة الدفع'),
                  ),
          ),
          const SizedBox(width: 6),
          _currencyBox(
            child: SelectBox<Currency>(
              value: line.currency,
              dense: true,
              items: LocalCur.saudi
                  ? [(Currency.sar, tr('ريال سعودي')), (Currency.usd, tr('دولار أمريكي')), (Currency.eur, tr('يورو أوروبي'))]
                  : [(Currency.usd, '\$'), (Currency.syp, tr('ل.س'))],
              fieldLabel: LocalCur.saudi
                  ? switch (line.currency) { Currency.sar => tr('ريال'), Currency.usd => tr('دولار'), Currency.eur => tr('يورو'), Currency.syp => tr('ل.س') }
                  : null,
              onChanged: (cur) => onChanged(line.copyWith(currency: cur)),
              semanticsLabel: tr('العملة'),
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
              semanticsLabel: line.isChange ? tr('الباقي للزبون') : tr('المبلغ'),
            ),
          ),
          const SizedBox(width: 6),
          IconCircleButton(
            icon: Icons.close_rounded,
            label: tr('حذف الدفعة'),
            onTap: onRemove,
            child: Text('×', style: TextStyle(fontSize: 16, color: c.value)),
          ),
        ],
      );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _group(line.method) == null || !LocalCur.saudi
          ? row
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                row,
                const SizedBox(height: 6),
                SelectBox<PayMethod>(
                  value: line.method,
                  dense: true,
                  items: [for (final m in otherPayMethods) (m, m.labelAr)],
                  onChanged: (m) => onChanged(line.copyWith(method: m)),
                  semanticsLabel: tr('طريقة الدفع الأخرى'),
                ),
              ],
            ),
    );
  }

  /// The method's box. The Saudi base in the lira ([room] = the row's
  /// width): half of what the fixed currency box leaves, never under
  /// [payMethodMinWidth] («شام كاش» whole), the amount takes the rest.
  /// Elsewhere a share of the row as before.
  static Widget _methodBox(double? room, {required Widget child}) => room == null || !room.isFinite
      ? Expanded(flex: 13, child: child)
      : SizedBox(width: math.max(payMethodMinWidth, (room - payCurrencyWidth - 18 - 40) / 2), child: child);

  /// The currency's box. The Saudi base in the lira (Syrian market): wide
  /// enough for «ل.س» and «\$» whole on a phone (owner, 2026-12-30: «ل....»
  /// at 360 dp). Elsewhere a share of the row as before.
  static Widget _currencyBox({required Widget child}) =>
      HomeShop.saudi && !LocalCur.saudi ? SizedBox(width: payCurrencyWidth, child: child) : Expanded(flex: 8, child: child);

  /// [m] when it belongs to «أخرى», else null.
  static PayMethod? _group(PayMethod m) => otherPayMethods.contains(m) ? m : null;
}

/// Width of the lira market's currency box: its padding (8 + 8), «ل.س» at
/// 16 px, the gap and the arrow, with room to spare.
const payCurrencyWidth = 72.0;

/// The least width of the lira market's method box: «شام كاش» at 16 px (57) with
/// the box's padding, gap and arrow.
const payMethodMinWidth = 98.0;

/// Payment methods of the Saudi showcase; [otherPayMethods] sit under «أخرى».
const saudiPayMethods = [PayMethod.cash, PayMethod.mada, PayMethod.visa, PayMethod.mastercard];
const otherPayMethods = [PayMethod.amex, PayMethod.tamara, PayMethod.tabby];

/// «المتبقي على العميل», or what goes back to them when they paid more.
class _SettleBox extends StatelessWidget {
  const _SettleBox(this.s);
  final Settlement s;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final back = s.change > 0;
    final due = s.remaining > 0;
    final label = back ? tr('المبلغ المُعاد للعميل') : tr('المتبقي على العميل');
    return Container(
      key: const ValueKey('saleSettle'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.soft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line, width: .5),
      ),
      child: MergeSemantics(
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.value))),
            LiraText(
              LocalCur.money(back ? s.change : s.remaining),
              textDirection: TextDirection.ltr,
              style: numberStyle(c, size: 18).copyWith(color: due ? c.danger : c.value),
            ),
          ],
        ),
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
            child: LiraText(
              tx('القطعة $index${piece.note.isEmpty ? '' : ' · ${piece.note}'} · عيار ${piece.karat} · ${fw(piece.weight)} غ · ${LocalCur.money(piece.price)}', tr('القطعة {0}{1} · عيار {2} · {3} جم · {4}', [index, piece.note.isEmpty ? '' : ' · ${piece.note}', piece.karat, fw(piece.weight), LocalCur.money(piece.price)])),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          IconButton(onPressed: onRemove, icon: const Icon(Icons.close, size: 18), tooltip: tr('حذف القطعة')),
        ],
      ),
    );
  }
}
