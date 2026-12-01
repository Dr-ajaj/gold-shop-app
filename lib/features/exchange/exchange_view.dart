/// The تبديل segment: old gold in, new piece out, with a clear summary.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'exchange_logic.dart';

class ExchangeView extends ConsumerStatefulWidget {
  const ExchangeView({super.key});
  @override
  ConsumerState<ExchangeView> createState() => _ExchangeViewState();
}

class _ExchangeViewState extends ConsumerState<ExchangeView> {
  late String _date = ref.read(clockProvider).today();
  late int _oldKarat = ref.read(selKaratProvider);
  late int _newKarat = ref.read(selKaratProvider);
  final _oldW = TextEditingController();
  final _newW = TextEditingController();
  final _newPrice = TextEditingController();
  final _excess = TextEditingController();
  final _note = TextEditingController();
  String? _customerId;
  bool _autoPrice = true;
  bool _busy = false;
  String _err = '';

  @override
  void initState() {
    super.initState();
    for (final c in [_oldW, _newW, _excess]) {
      c.addListener(_changed);
    }
    _newPrice.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_oldW, _newW, _newPrice, _excess, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(_fillPrice);

  /// New piece price = screen sell price × weight, until the user types one.
  void _fillPrice() {
    if (!_autoPrice) return;
    final p = gramPrice(ref.read(pricesStateProvider).value, _newKarat, Side.sell);
    final w = parseNum(_newW.text);
    final v = (p != null && w.isFinite && w > 0) ? jsNum((p * w * 100).round() / 100) : '';
    if (_newPrice.text != v) _newPrice.value = TextEditingValue(text: v);
  }

  double get _screenBuy => gramPrice(ref.read(pricesStateProvider).value, _oldKarat, Side.buy) ?? double.nan;

  ExchangeCalc? _calc() {
    final ow = parseNum(_oldW.text), nw = parseNum(_newW.text), np = parseNum(_newPrice.text);
    final buy = _screenBuy;
    if (!(ow > 0) || !(nw > 0) || !(np >= 0) || !buy.isFinite) return null;
    return exchangeCalc(oldWeight: ow, screenBuy: buy, newWeight: nw, newPrice: np, excessPerGram: parseNum(_excess.text));
  }

  Future<void> _save() async {
    final calc = _calc();
    String? e;
    if (!_screenBuy.isFinite) {
      e = 'ما في سعر شراء لعيار $_oldKarat — حدّث الأسعار أو أدخلها يدوي';
    } else if (!(parseNum(_oldW.text) > 0)) {
      e = 'أدخل وزن الدهب القديم';
    } else if (!(parseNum(_newW.text) > 0)) {
      e = 'أدخل وزن القطعة الجديدة';
    } else if (!(parseNum(_newPrice.text) >= 0)) {
      e = 'أدخل سعر القطعة الجديدة';
    } else if (calc != null && calc.hasExcess && !(parseNum(_excess.text) > 0)) {
      e = 'أدخل سعر الغرام للوزن الزايد';
    }
    if (e != null || calc == null) {
      setState(() => _err = e ?? 'تأكد من القيم');
      return;
    }
    final ps = ref.read(pricesStateProvider).value;
    final pick = ref.read(shopSettingsProvider).value?.pricePick ?? Side.sell;
    final rec = buildExchange(
      date: _date,
      oldKarat: _oldKarat,
      oldWeight: parseNum(_oldW.text),
      newKarat: _newKarat,
      newWeight: parseNum(_newW.text),
      newBasePerGram: gramPrice(ps, _newKarat, pick) ?? 0,
      calc: calc,
      customerId: _customerId,
      note: _note.text,
    );
    setState(() {
      _busy = true;
      _err = '';
    });
    try {
      await ref.read(salesRepoProvider).add(rec.sale);
      await ref.read(purchasesRepoProvider).add(rec.purchase);
    } on DataException catch (x) {
      if (mounted) setState(() => _err = x.messageAr);
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    showToast(context, 'انحفظ التبديل ✓');
    setState(() {
      for (final c in [_oldW, _newW, _excess, _note]) {
        c.clear();
      }
      _autoPrice = true;
      _newPrice.clear();
      _customerId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    ref.watch(pricesStateProvider); // re-value on price refresh
    // New day while open: follow it only if the date was still the old today.
    ref.listen<String>(todayProvider, (prev, next) {
      if (prev != null && _date == prev) setState(() => _date = next);
    });
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final calc = _calc();
    final buy = _screenBuy;
    final excess = calc?.hasExcess ?? (parseNum(_oldW.text) > parseNum(_newW.text) && parseNum(_newW.text) > 0);
    return GCard(
      semanticsLabel: 'تبديل',
      title: 'تبديل دهب',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TwoCols(
            Field(label: 'اليوم', child: ReadOnlyBox(dayNameAr(_date), numeric: false, semanticsLabel: 'اليوم')),
            Field(
              label: 'التاريخ',
              child: PickerBox(
                text: _date,
                icon: Icons.calendar_today_outlined,
                semanticsLabel: 'التاريخ',
                onTap: () async {
                  final d = await pickDay(context, _date);
                  if (d != null) setState(() => _date = d);
                },
              ),
            ),
          ),
          Field(
            label: 'الزبون (اختياري)',
            child: SelectBox<String>(
              value: _customerId ?? '',
              semanticsLabel: 'الزبون',
              items: [('', '— بدون —'), for (final cu in customers) (cu.id, cu.name)],
              onChanged: (v) => setState(() => _customerId = v.isEmpty ? null : v),
            ),
          ),
          const CardTitle('الدهب القديم (من الزبون)'),
          TwoCols(
            Field(
              label: 'العيار',
              child: SelectBox<int>(
                key: const ValueKey('exOldKarat'),
                value: _oldKarat,
                numeric: true,
                semanticsLabel: 'عيار الدهب القديم',
                items: [for (final k in formKarats) (k, '$k')],
                onChanged: (k) => setState(() => _oldKarat = k),
              ),
            ),
            Field(
              label: 'الوزن (غ)',
              child: AppInput(key: const ValueKey('exOldW'), controller: _oldW, numeric: true, semanticsLabel: 'وزن الدهب القديم'),
            ),
          ),
          SmallText(buy.isFinite ? 'سعر الشراء عالشاشة: ${f2(buy)} \$/غ' : 'ما في سعر شراء لهالعيار', color: c.label),
          const SizedBox(height: 10),
          const CardTitle('القطعة الجديدة (من المخزون)'),
          TwoCols(
            Field(
              label: 'العيار',
              child: SelectBox<int>(
                key: const ValueKey('exNewKarat'),
                value: _newKarat,
                numeric: true,
                semanticsLabel: 'عيار القطعة الجديدة',
                items: [for (final k in formKarats) (k, '$k')],
                onChanged: (k) => setState(() {
                  _newKarat = k;
                  _fillPrice();
                }),
              ),
            ),
            Field(
              label: 'الوزن (غ)',
              child: AppInput(key: const ValueKey('exNewW'), controller: _newW, numeric: true, semanticsLabel: 'وزن القطعة الجديدة'),
            ),
          ),
          Field(
            label: 'سعر القطعة \$',
            child: AppInput(
              key: const ValueKey('exNewPrice'),
              controller: _newPrice,
              numeric: true,
              semanticsLabel: 'سعر القطعة الجديدة بالدولار',
              onChanged: (_) => _autoPrice = false,
            ),
          ),
          Field(
            label: 'ملاحظة',
            child: AppInput(controller: _note, semanticsLabel: 'ملاحظة'),
          ),
          if (excess)
            Field(
              label: 'سعر الغرام للوزن الزايد \$ (مطلوب)',
              child: AppInput(key: const ValueKey('exExcess'), controller: _excess, numeric: true, semanticsLabel: 'سعر الغرام للوزن الزايد'),
            ),
          ResultBox(
            child: calc == null
                ? const SmallText('يظهر الملخص بعد إدخال الأوزان والسعر')
                : Column(
                    key: const ValueKey('exSummary'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Kv('${fw(calc.matchedGrams)} غ × ${f2(buy)} \$', '${f2(calc.matchedValue)} \$'),
                      if (calc.hasExcess) Kv('الزايد ${fw(calc.excessGrams)} غ × ${f2(parseNum(_excess.text).isFinite ? parseNum(_excess.text) : 0)} \$', '${f2(calc.excessValue)} \$'),
                      Kv('قيمة الدهب القديم', '${f2(calc.oldValue)} \$'),
                      Kv('سعر القطعة الجديدة', '${f2(calc.newPrice)} \$'),
                      HeroBox(
                        label: calc.difference >= 0 ? 'على الزبون يدفع' : 'نرجّع للزبون',
                        child: NetText(calc.difference.abs(), text: f2(calc.difference.abs()), suffix: ' \$'),
                      ),
                    ],
                  ),
          ),
          ErrText(_err),
          PillButton(label: _busy ? 'عم نحفظ…' : 'حفظ التبديل', onPressed: _busy ? null : _save),
        ],
      ),
    );
  }
}
