/// The تبديل segment: old gold in, new piece out, with a clear summary.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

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
    if (refuseHiddenWrite(context)) return;
    final calc = _calc();
    String? e;
    if (!_screenBuy.isFinite) {
      e = tx('ما في سعر شراء لعيار $_oldKarat — حدّث الأسعار أو أدخلها يدوي', 'لا يوجد سعر شراء لعيار $_oldKarat — حدّث الأسعار أو أدخلها يدوياً');
    } else if (!(parseNum(_oldW.text) > 0)) {
      e = tx('أدخل وزن الدهب القديم', 'أدخل وزن الذهب القديم');
    } else if (!(parseNum(_newW.text) > 0)) {
      e = 'أدخل وزن القطعة الجديدة';
    } else if (!(parseNum(_newPrice.text) >= 0)) {
      e = 'أدخل سعر القطعة الجديدة';
    } else if (calc != null && calc.hasExcess && !(parseNum(_excess.text) > 0)) {
      e = tx('أدخل سعر الغرام للوزن الزايد', 'أدخل سعر الجرام للوزن الزائد');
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
    showToast(context, tx('انحفظ التبديل ✓', 'تم حفظ الاستبدال ✓'));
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
    final calc = _calc();
    final buy = _screenBuy;
    final excess = calc?.hasExcess ?? (parseNum(_oldW.text) > parseNum(_newW.text) && parseNum(_newW.text) > 0);
    return GCard(
      semanticsLabel: tx('تبديل', 'استبدال'),
      title: tx('تبديل دهب', 'استبدال الذهب'),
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
            label: tx('الزبون (اختياري)', 'العميل (اختياري)'),
            child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
          ),
          CardTitle(tx('الدهب القديم (من الزبون)', 'الذهب القديم (من العميل)')),
          TwoCols(
            Field(
              label: 'العيار',
              child: SelectBox<int>(
                key: const ValueKey('exOldKarat'),
                value: _oldKarat,
                numeric: true,
                semanticsLabel: tx('عيار الدهب القديم', 'عيار الذهب القديم'),
                items: [for (final k in formKarats) (k, '$k')],
                onChanged: (k) => setState(() => _oldKarat = k),
              ),
            ),
            Field(
              label: tx('الوزن (غ)', 'الوزن (جم)'),
              child: AppInput(key: const ValueKey('exOldW'), controller: _oldW, numeric: true, semanticsLabel: tx('وزن الدهب القديم', 'وزن الذهب القديم')),
            ),
          ),
          SmallText(buy.isFinite ? tx('سعر الشراء عالشاشة: ${f2(buy)} \$/غ', 'سعر الشراء المعروض: ${f2(buy)} \$/جم') : tx('ما في سعر شراء لهالعيار', 'لا يوجد سعر شراء لهذا العيار'), color: c.label),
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
              label: tx('الوزن (غ)', 'الوزن (جم)'),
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
              label: tx('سعر الغرام للوزن الزايد \$ (مطلوب)', 'سعر الجرام للوزن الزائد \$ (مطلوب)'),
              child: AppInput(key: const ValueKey('exExcess'), controller: _excess, numeric: true, semanticsLabel: tx('سعر الغرام للوزن الزايد', 'سعر الجرام للوزن الزائد')),
            ),
          ResultBox(
            child: calc == null
                ? const SmallText('يظهر الملخص بعد إدخال الأوزان والسعر')
                : Column(
                    key: const ValueKey('exSummary'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Kv(tx('${fw(calc.matchedGrams)} غ × ${f2(buy)} \$', '${fw(calc.matchedGrams)} جم × ${f2(buy)} \$'), '${f2(calc.matchedValue)} \$'),
                      if (calc.hasExcess) Kv(tx('الزايد ${fw(calc.excessGrams)} غ × ${f2(parseNum(_excess.text).isFinite ? parseNum(_excess.text) : 0)} \$', 'الزائد ${fw(calc.excessGrams)} جم × ${f2(parseNum(_excess.text).isFinite ? parseNum(_excess.text) : 0)} \$'), '${f2(calc.excessValue)} \$'),
                      Kv(tx('قيمة الدهب القديم', 'قيمة الذهب القديم'), '${f2(calc.oldValue)} \$'),
                      Kv('سعر القطعة الجديدة', '${f2(calc.newPrice)} \$'),
                      HeroBox(
                        label: calc.difference >= 0 ? tx('على الزبون يدفع', 'المبلغ المطلوب من العميل') : tx('نرجّع للزبون', 'المبلغ المستحق للعميل'),
                        child: NetText(calc.difference.abs(), text: f2(calc.difference.abs()), suffix: ' \$'),
                      ),
                    ],
                  ),
          ),
          ErrText(_err),
          PillButton(label: _busy ? tx('عم نحفظ…', 'جارٍ الحفظ…') : tx('حفظ التبديل', 'حفظ الاستبدال'), onPressed: _busy ? null : _save),
        ],
      ),
    );
  }
}
