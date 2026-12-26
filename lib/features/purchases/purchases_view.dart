/// The شراء segment: month nav + sold-vs-bought comparison, «+ شراء جديد»,
/// the purchase form, and purchases grouped by day (renderBuy / openPForm).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/close_x.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_cap.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/settings/widgets/pay_out_field.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:gold_shop_app/data/showcase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../sales/entry_guard.dart';
import 'purchases_providers.dart';

class PurchasesView extends ConsumerWidget {
  const PurchasesView({super.key, required this.formKey, this.showSummary = true});
  final GlobalKey formKey;

  /// False when [PurchaseSummaryCard] is shown elsewhere (side column).
  final bool showSummary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(purchaseFormProvider);
    final ym = ref.watch(buyMonthProvider);
    final purch = ref.watch(monthPurchasesProvider(ym)).value ?? const <Purchase>[];
    final scrap = ref.watch(monthScrapProvider(ym)).value ?? const <ScrapPurchase>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showSummary) const PurchaseSummaryCard(),
        if (form == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: SnowCap(
              seed: 'newPurchase',
              radius: 24,
              child: PillButton(
                label: tr('+ شراء جديد'),
                onPressed: () {
                  ref.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
                  _reveal(formKey);
                },
              ),
            ),
          ),
        // Each request gets its own form, as for sales.
        if (form != null && !isDesktopLayout(context))
          KeyedSubtree(key: formKey, child: PurchaseFormCard(key: ObjectKey(form), request: form)),
        _PurchaseList(list: purch, scrap: scrap, formKey: formKey),
      ],
    );
  }
}

/// Month nav + the sold-vs-bought comparison of that month.
class PurchaseSummaryCard extends ConsumerWidget {
  const PurchaseSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ym = ref.watch(buyMonthProvider);
    final cur = ref.watch(todayProvider.select((d) => d.substring(0, 7)));
    final sales = ref.watch(monthSalesProvider(ym)).value ?? const <Sale>[];
    // «كسر» records sit in the list only: never in the comparison below.
    final purch = ref.watch(monthPurchasesProvider(ym)).value ?? const <Purchase>[];
    final cmp = monthCompare(sales.where((s) => s.counts).map((s) => s.monthSale), purch.map((p) => p.input), ym);
    final m = ref.read(buyMonthProvider.notifier);
    return GCard(
      semanticsLabel: tr('الشهر'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                NavArrow(glyph: '›', label: tr('الشهر السابق'), onTap: () => m.set(shiftYm(ym, -1))),
                const SizedBox(width: 4),
                Expanded(
                  child: PickerBox(
                    text: monthLabel(ym),
                    numeric: false,
                    semanticsLabel: tr('الشهر'),
                    onTap: () async {
                      final x = await pickMonth(context, ym, max: cur);
                      if (x != null) m.set(x);
                    },
                  ),
                ),
                const SizedBox(width: 4),
                NavArrow(
                  glyph: '‹',
                  label: tr('الشهر التالي'),
                  enabled: ym.compareTo(cur) < 0,
                  onTap: () => m.set(shiftYm(ym, 1)),
                ),
              ],
            ),
          ),
          _CompareSummary(c: cmp),
        ],
      ),
    );
  }
}

void _reveal(GlobalKey key) => WidgetsBinding.instance.addPostFrameCallback((_) {
  final ctx = key.currentContext;
  if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300));
});

/// `buySummaryHTML`
class _CompareSummary extends StatelessWidget {
  const _CompareSummary({required this.c});
  final MonthCompare c;

  @override
  Widget build(BuildContext context) {
    final st = c.diff > 1e-9
        ? tr('اشتريت وزناً أكبر من المباع — مكسب من فرق التعويض')
        : c.diff < -1e-9
        ? tr('الوزن المشترى لم يعوّض كامل الوزن المباع')
        : tr('الوزن المشترى يساوي الوزن المباع');
    return StatGrid(
      key: const ValueKey('buySummary'),
      tiles: [
        StatTile(
          wide: true,
          hero: true,
          label: tx('الربح الإضافي من فرق التعويض (غرام)', 'الربح الإضافي من فرق التعويض (جرام)'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NetText(c.extra, text: sg(c.extra)),
              Padding(padding: const EdgeInsets.only(top: 4), child: SmallText(st, size: 12)),
            ],
          ),
        ),
        StatTile(label: tx('الوزن المباع (غ)', 'الوزن المباع (جم)'), value: f4(c.soldW)),
        StatTile(label: tx('الوزن المشترى (غ)', 'الوزن المشترى (جم)'), value: f4(c.boughtW)),
        StatTile(wide: true, label: tx('فرق الوزن (غ)', 'فرق الوزن (جم)'), value: sg(c.diff)),
        StatTile(label: tr('المقبوض من المبيعات {0}', [LocalCur.sym]), value: LocalCur.n2(c.received)),
        StatTile(label: tr('قيمة المشتريات {0}', [LocalCur.sym]), value: LocalCur.n2(c.boughtV)),
        StatTile(wide: true, label: tx('متوسط سعر شراء الغرام ${LocalCur.sym}', tr('متوسط سعر شراء الجرام {0}', [LocalCur.sym])), value: c.avg == null ? '—' : LocalCur.n4(c.avg)),
        StatTile(
          wide: true,
          label: tr('عدد العمليات'),
          child: SmallText(tr('{0} بيع · {1} شراء', [fCount(c.salesCount), fCount(c.purchCount)]), size: 12),
        ),
      ],
    );
  }
}

class _PurchaseList extends ConsumerWidget {
  const _PurchaseList({required this.list, required this.formKey, this.scrap = const []});
  final List<Purchase> list;
  final List<ScrapPurchase> scrap;
  final GlobalKey formKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    if (ref.watch(numbersMaskedProvider)) return const HiddenDataCard();
    if (list.isEmpty && scrap.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 24, horizontal: 8),
        child: Center(child: SmallText(tr('لا توجد عمليات شراء في هذا الشهر'), size: 16)),
      );
    }
    final by = <String, List<Purchase>>{};
    for (final p in list) {
      (by[p.date] ??= []).add(p);
    }
    final scrapBy = <String, List<ScrapPurchase>>{};
    for (final s in scrap) {
      (scrapBy[s.date] ??= []).add(s);
    }
    final days = {...by.keys, ...scrapBy.keys}.toList()..sort((a, b) => b.compareTo(a));
    DateTime at(Object x) => (x is Purchase ? x.createdAt : (x as ScrapPurchase).createdAt) ?? DateTime(0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in days) ...[
          Builder(
            builder: (_) {
              final g = by[d] ?? const <Purchase>[];
              final w = g.fold(0.0, (a, x) => a + x.weight);
              final sg = scrapBy[d] ?? const <ScrapPurchase>[];
              final sw = sg.fold(0.0, (a, x) => a + x.weight);
              final parts = [
                if (g.isNotEmpty) tx('${fCount(g.length)} شراء · \u2066${f4(w)}\u2069 غ', tr('{0} شراء · \u2066{1}\u2069 جم', [fCount(g.length), f4(w)])),
                if (sg.isNotEmpty) tx('${fCount(sg.length)} كسر · \u2066${f4(sw)}\u2069 غ', tr('{0} كسر · \u2066{1}\u2069 جم', [fCount(sg.length), f4(sw)])),
              ];
              return Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                child: SmallText('${dayNameAr(d)} \u2066$d\u2069 · ${parts.join(' · ')}', size: 12, bold: true),
              );
            },
          ),
          // Purchases and «كسر» of the day, mixed by entry time.
          for (final x in <Object>[...?by[d], ...?scrapBy[d]]..sort((a, b) => at(a).compareTo(at(b))))
            if (x case final ScrapPurchase s)
              _ScrapCard(
                s: s,
                onTap: () {
                  ref.read(purchaseFormProvider.notifier).open(PurchaseFormRequest.editScrap(s));
                  _reveal(formKey);
                },
              )
            else if (x case final Purchase p)
            Container(
              key: ValueKey(p.id),
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.line, width: .5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tx('\u2066${f4(p.weight)}\u2069 غ', tr('\u2066{0}\u2069 جم', [f4(p.weight)])),
                          style: TextStyle(fontWeight: FontWeight.w700, color: c.text),
                        ),
                      ),
                      Flexible(child: Badge2(tx('عيار ${p.karat} · \u2066${LocalCur.n2(p.price)}\u2069 ${LocalCur.sym} للغرام', tr('عيار {0} · \u2066{1}\u2069 {2} للجرام', [p.karat, LocalCur.n2(p.price), LocalCur.sym])))),
                    ],
                  ),
                  Kv(tx('سعر الغرام ${LocalCur.sym}', tr('سعر الجرام {0}', [LocalCur.sym])), LocalCur.n2(p.price)),
                  Kv(tr('الإجمالي {0}', [LocalCur.sym]), LocalCur.n2(p.total.isFinite ? p.total : p.price * p.weight)),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TwoCols(
                      PillButton(
                        label: tr('تعديل'),
                        kind: BtnKind.ghost,
                        small: true,
                        onPressed: () {
                          ref.read(purchaseFormProvider.notifier).open(PurchaseFormRequest(p));
                          _reveal(formKey);
                        },
                      ),
                      PillButton(
                        label: tr('حذف'),
                        kind: BtnKind.danger,
                        small: true,
                        onPressed: () async {
                          final ok = await askConfirm(
                            context,
                            title: tr('حذف الشراء'),
                            message: tr('هل تريد حذف عملية الشراء هذه؟'),
                            okText: tr('حذف'),
                            danger: true,
                          );
                          if (!ok) return;
                          try {
                            await ref.read(purchasesRepoProvider).delete(p.id);
                            if (context.mounted) showToast(context, tr('تم الحذف ✓'));
                          } on DataException catch (e) {
                            if (context.mounted) showToast(context, e.messageAr);
                          }
                        },
                      ),
                      gap: 8,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class PurchaseFormCard extends ConsumerStatefulWidget {
  const PurchaseFormCard({super.key, required this.request});
  final PurchaseFormRequest request;
  @override
  ConsumerState<PurchaseFormCard> createState() => _PurchaseFormCardState();
}

class _PurchaseFormCardState extends ConsumerState<PurchaseFormCard> {
  Purchase? get _editing => widget.request.editing;
  ScrapPurchase? get _editingScrap => widget.request.scrap;
  late String _date;
  late int _karat;
  final _price = TextEditingController();
  final _weight = TextEditingController();
  String? _customerId;
  bool _auto = true;

  /// «كسر» picked (tool open) or a scrap record opened for edit.
  late bool _scrap;
  ScrapDiscount _mode = ScrapDiscount.perGram;
  final _discount = TextEditingController();

  /// Discount not typed by hand yet: follows the last scrap of the karat.
  bool _discAuto = true;

  /// The locked «كسر» option was tapped: show its one-line note.
  bool _scrapLockedTap = false;
  String _err = '';
  bool _busy = false;
  late final _pay = PayOutController(ref, _editing?.paidBy ?? _editingScrap?.paidBy);
  final _tick = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    final p = _editing;
    final sp = _editingScrap;
    final today = ref.read(clockProvider).today(); // fresh, not a cached day
    final ym = ref.read(buyMonthProvider);
    _scrap = sp != null;
    _date = p?.date ?? sp?.date ?? (ym == today.substring(0, 7) ? today : '$ym-01');
    _karat = p?.karat ?? sp?.karat ?? ref.read(selKaratProvider);
    _auto = p == null && sp == null;
    _customerId = p?.customerId ?? sp?.customerId;
    if (p != null) {
      _price.text = jsNum(p.price);
      _weight.text = jsNum(p.weight);
    } else if (sp != null) {
      _price.text = jsNum(sp.goldPrice);
      _weight.text = jsNum(sp.weight);
      _mode = sp.mode;
      _discount.text = jsNum(sp.discount);
      _discAuto = false;
    } else {
      _autoPrice();
    }
    _price.addListener(() => _tick.value++);
    _weight.addListener(() => _tick.value++);
    _discount.addListener(() => _tick.value++);
  }

  @override
  void dispose() {
    _price.dispose();
    _weight.dispose();
    _discount.dispose();
    _tick.dispose();
    _pay.dispose();
    super.dispose();
  }

  /// Karat buy price of today, else the last purchase price.
  void _autoPrice() {
    if (_editing != null || _editingScrap != null || !_auto) return;
    final ps = ref.read(pricesStateProvider).value;
    double? v = ps?.usdPerGram(_karat, Side.buy);
    if (v == null) {
      final all = [...?ref.read(allPurchasesProvider).value]
        ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      v = (all.where((p) => p.date == _date).firstOrNull ?? all.firstOrNull)?.price;
    }
    _price.text = v == null ? '' : LocalCur.input(v);
  }

  /// Mode and discount of the newest scrap of [_karat] (new records only,
  /// until the discount is typed by hand). Nothing to copy: left as it is.
  void _prefillDiscount() {
    if (_editingScrap != null || !_discAuto) return;
    final all = [...?ref.read(allScrapProvider).value]
      ..sort((a, b) {
        final d = b.date.compareTo(a.date);
        return d != 0 ? d : (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0));
      });
    final last = all.where((s) => s.karat == _karat).firstOrNull;
    if (last == null) return;
    _mode = last.mode;
    _discount.text = last.mode == ScrapDiscount.perGram ? LocalCur.input(last.discount) : jsNum(last.discount);
  }

  /// The typed discount: a percentage, or an amount per gram (USD).
  double get _discountValue => _mode == ScrapDiscount.percent ? parseNum(_discount.text) : LocalCur.parse(_discount.text);

  Future<void> _saveScrap() async {
    if (refuseHiddenWrite(context) || _busy) return;
    final gold = LocalCur.parse(_price.text), disc = _discountValue, weight = parseNum(_weight.text);
    String? e;
    if (_date.isEmpty) {
      e = tr('اختر التاريخ');
    } else if (!(gold > 0)) {
      e = tx('أدخل سعر غرام الذهب', 'أدخل سعر جرام الذهب');
    } else if (!(disc >= 0)) {
      e = tr('أدخل خصم الكسر');
    } else if (!scrapPricePerGram(gold, _mode, disc).isFinite) {
      e = _mode == ScrapDiscount.percent ? tx('نسبة الخصم لازم تكون أقل من 100', 'يجب أن تكون نسبة الخصم أقل من 100') : tx('الخصم أكبر من سعر الغرام', 'الخصم أكبر من سعر الجرام');
    } else if (!(weight > 0)) {
      e = tr('أدخل الوزن المشترى');
    } else if (_pay.value == null) {
      e = tr('أدخل سعر السوق للّيرة');
    }
    if (e != null) {
      setState(() => _err = e!);
      return;
    }
    final old = _editingScrap;
    if (old == null || old.goldPrice != gold || old.weight != weight || old.karat != _karat) {
      final ok = await confirmEntry(context, ref, date: _date, pieces: [(karat: _karat, price: gold, weight: weight)], history: boughtWeights(ref));
      if (!mounted || !ok) return;
    }
    final repo = ref.read(scrapRepoProvider);
    _busy = true;
    try {
      final rec = ScrapPurchase.create(
        id: old?.id,
        date: _date,
        karat: _karat,
        goldPrice: gold,
        mode: _mode,
        discount: disc,
        weight: weight,
        note: old?.note ?? '',
        customerId: _customerId,
        paidBy: _pay.value,
      );
      if (old == null) {
        await repo.add(rec);
      } else {
        await repo.update(rec);
      }
    } on DataException catch (x) {
      if (mounted) setState(() => _err = x.messageAr);
      return;
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    ref.read(buyMonthProvider.notifier).set(_date.substring(0, 7));
    showToast(context, tr('تم الحفظ ✓'));
    ref.read(purchaseFormProvider.notifier).close();
  }

  Future<void> _deleteScrap() async {
    final old = _editingScrap;
    if (old == null) return;
    final ok = await askConfirm(
      context,
      title: tr('حذف الكسر'),
      message: tr('هل تريد حذف شراء الكسر هذا؟'),
      okText: tr('حذف'),
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(scrapRepoProvider).delete(old.id);
    } on DataException catch (x) {
      if (mounted) setState(() => _err = x.messageAr);
      return;
    }
    if (!mounted) return;
    showToast(context, tr('تم الحذف ✓'));
    ref.read(purchaseFormProvider.notifier).close();
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context) || _busy) return;
    final price = LocalCur.parse(_price.text), weight = parseNum(_weight.text);
    String? e;
    if (_date.isEmpty) {
      e = tr('اختر التاريخ');
    } else if (!(price > 0)) {
      e = tx('أدخل سعر غرام الذهب', 'أدخل سعر جرام الذهب');
    } else if (!(weight > 0)) {
      e = tr('أدخل الوزن المشترى');
    } else if (_pay.value == null) {
      e = tr('أدخل سعر السوق للّيرة');
    }
    if (e != null) {
      setState(() => _err = e!);
      return;
    }
    final old = _editing;
    if (old == null || old.price != price || old.weight != weight || old.karat != _karat) {
      final ok = await confirmEntry(context, ref, date: _date, pieces: [(karat: _karat, price: price, weight: weight)], history: boughtWeights(ref));
      if (!mounted || !ok) return;
    }
    final repo = ref.read(purchasesRepoProvider);
    _busy = true;
    try {
      if (old == null) {
        await repo.add(Purchase.create(date: _date, karat: _karat, price: price, weight: weight, customerId: _customerId, paidBy: _pay.value));
      } else {
        await repo.update(
          old.copyWith(
            date: _date,
            karat: _karat,
            price: price,
            weight: weight,
            total: purchaseTotal(price, weight),
            customerId: () => _customerId,
            paidBy: _pay.value,
          ),
        );
      }
    } on DataException catch (x) {
      if (mounted) setState(() => _err = x.messageAr);
      return;
    } finally {
      _busy = false;
    }
    if (!mounted) return;
    ref.read(buyMonthProvider.notifier).set(_date.substring(0, 7));
    showToast(context, tr('تم الحفظ ✓'));
    ref.read(purchaseFormProvider.notifier).close();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(displayCurrencyProvider, (_, _) {
      // Amounts typed in the old currency would be read as the new one.
      if (LocalCur.showcase) ref.read(purchaseFormProvider.notifier).close();
    });
    final scrapOpen = ref.watch(featureOpenProvider(ToolKeys.scrap));
    if (scrapOpen) {
      // The last discount per karat may arrive after the form opened.
      ref.listen(allScrapProvider, (_, next) {
        if (_scrap && _discAuto && _discount.text.isEmpty && next.hasValue) setState(_prefillDiscount);
      });
    }
    final scrap = _scrap;
    return GCard(
    semanticsLabel: scrap ? tr('نموذج شراء الكسر') : tr('نموذج الشراء'),
    title: _editing != null
        ? tr('تعديل عملية شراء')
        : _editingScrap != null
        ? tr('تعديل شراء كسر')
        : tr('شراء جديد'),
    trailing: isSaudiMode(context) && !isDesktopLayout(context)
        ? CloseX(onPressed: () => ref.read(purchaseFormProvider.notifier).close())
        : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tool الكسر: locked (faded look only) until the developer opens it
        // for the shop; when open, «كسر» swaps in the scrap fields below.
        // The purchase calculation stays as it is.
        if (_editing == null && _editingScrap == null) ...[
          SegControl<bool>(
            small: true,
            semanticsLabel: tr('نوع الشراء'),
            options: [(false, tx('ذهب عادي', 'ذهب جديد')), (true, tr('كسر'))],
            selected: scrapOpen && scrap,
            locked: {if (!scrapOpen) true},
            onLockedTap: (_) => setState(() => _scrapLockedTap = true),
            onChanged: (v) {
              if (!scrapOpen || v == _scrap) return;
              setState(() {
                _scrap = v;
                _err = '';
                if (v) _prefillDiscount();
              });
            },
          ),
          if (_scrapLockedTap) ...[
            LockedToolNote(tx('الكسر مقفل لهذا المحل. هذا شكله فقط.', 'شراء الكسر غير مفعّل لهذا المحل. هذا عرض توضيحي فقط.')),
            LockedLook(message: tx('الكسر مقفل لهذا المحل', 'شراء الكسر غير مفعّل لهذا المحل'), child: _ScrapLook()),
            const SizedBox(height: 12),
          ],
        ],
        TwoCols(
          Field(label: tr('اليوم'), child: ReadOnlyBox(dayNameAr(_date), numeric: false, semanticsLabel: tr('اليوم'))),
          Field(
            label: tr('التاريخ'),
            child: PickerBox(
              text: _date,
              icon: Icons.calendar_today_outlined,
              semanticsLabel: tr('التاريخ'),
              onTap: () async {
                final d = await pickDay(context, _date);
                if (d != null) {
                  setState(() {
                    _date = d;
                    _auto = true;
                    _autoPrice();
                  });
                }
              },
            ),
          ),
        ),
        TwoCols(
          Field(
            label: tr('العيار'),
            child: SelectBox<int>(
              value: _karat,
              numeric: true,
              semanticsLabel: tr('العيار'),
              items: [for (final k in formKarats) (k, '$k')],
              onChanged: (k) => setState(() {
                _karat = k;
                _auto = true;
                _autoPrice();
                if (_scrap) {
                  _discAuto = true;
                  _prefillDiscount();
                }
              }),
            ),
          ),
          Field(
            label: tx('سعر غرام الذهب ${LocalCur.sym}', tr('سعر جرام الذهب {0}', [LocalCur.sym])),
            child: AppInput(
              controller: _price,
              numeric: true,
              semanticsLabel: tx('سعر غرام الذهب ${LocalCur.nameAr}', tr('سعر جرام الذهب {0}', [LocalCur.nameAr])),
              onChanged: (_) => _auto = false,
            ),
          ),
        ),
        if (scrap) ...[
          SegControl<ScrapDiscount>(
            small: true,
            semanticsLabel: tr('نوع خصم الكسر'),
            options: [(ScrapDiscount.perGram, tx('خصم لكل غرام ${LocalCur.sym}', tr('خصم لكل جرام {0}', [LocalCur.sym]))), (ScrapDiscount.percent, tr('خصم نسبة %'))],
            selected: _mode,
            onChanged: (m) => setState(() {
              _mode = m;
              _discAuto = false;
              _tick.value++;
            }),
          ),
          TwoCols(
            Field(
              label: _mode == ScrapDiscount.perGram ? tx('خصم الكسر ${LocalCur.sym} للغرام (عيار $_karat)', tr('خصم الكسر {0} للجرام (عيار {1})', [LocalCur.sym, _karat])) : tr('خصم الكسر % (عيار {0})', [_karat]),
              child: AppInput(
                key: const ValueKey('scrapDiscount'),
                controller: _discount,
                numeric: true,
                semanticsLabel: tr('خصم الكسر'),
                onChanged: (_) => _discAuto = false,
              ),
            ),
            Field(
              label: tx('سعر غرام الكسر ${LocalCur.sym}', tr('سعر جرام الكسر {0}', [LocalCur.sym])),
              child: ValueListenableBuilder(
                valueListenable: _tick,
                builder: (_, _, _) {
                  final v = scrapPricePerGram(LocalCur.parse(_price.text), _mode, _discountValue);
                  return ReadOnlyBox(v.isFinite ? LocalCur.n2(v) : '—', semanticsLabel: tx('سعر غرام الكسر', 'سعر جرام الكسر'));
                },
              ),
            ),
          ),
        ],
        Field(
          label: tx('الوزن المشترى (غ)', 'الوزن المشترى (جم)'),
          child: AppInput(controller: _weight, numeric: true, semanticsLabel: tx('الوزن المشترى بالغرام', 'الوزن المشترى بالجرام')),
        ),
        Field(
          label: tx('الزبون (اختياري)', 'العميل (اختياري)'),
          child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
        ),
        // The old gold of an exchange was not paid from the drawer.
        if (_editing?.exchangeId == null) PayOutField(controller: _pay, onChanged: () => setState(() {})),
        if (scrap)
          ValueListenableBuilder(
            valueListenable: _tick,
            builder: (_, _, _) {
              final sp = scrapPricePerGram(LocalCur.parse(_price.text), _mode, _discountValue);
              final w = parseNum(_weight.text);
              final ok = sp.isFinite && w.isFinite && w > 0;
              return ResultBox(
                child: ok
                    ? HeroBox(
                        label: tr('إجمالي الكسر {0} (سعر الكسر × الوزن)', [LocalCur.sym]),
                        child: NetText(sp * w, text: LocalCur.n2(sp * w), suffix: ''),
                      )
                    : SmallText(tr('يظهر إجمالي الكسر بعد إدخال السعر والخصم والوزن')),
              );
            },
          )
        else
        ValueListenableBuilder(
          valueListenable: _tick,
          builder: (_, _, _) {
            final p = LocalCur.parse(_price.text), w = parseNum(_weight.text);
            final ok = p.isFinite && p > 0 && w.isFinite && w > 0;
            return ResultBox(
              child: ok
                  ? HeroBox(
                      label: tx('الإجمالي ${LocalCur.sym} (سعر الغرام × الوزن)', tr('الإجمالي {0} (سعر الجرام × الوزن)', [LocalCur.sym])),
                      child: NetText(purchaseTotal(p, w), text: LocalCur.n2(purchaseTotal(p, w)), suffix: ''),
                    )
                  : SmallText(tr('يظهر الإجمالي بعد إدخال السعر والوزن')),
            );
          },
        ),
        ErrText(_err),
        TwoCols(
          PillButton(label: tr('حفظ'), onPressed: scrap ? _saveScrap : _save),
          PillButton(
            label: tr('إلغاء'),
            kind: BtnKind.ghost,
            onPressed: () => ref.read(purchaseFormProvider.notifier).close(),
          ),
        ),
        if (_editingScrap != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: PillButton(label: tr('حذف'), kind: BtnKind.danger, onPressed: _deleteScrap),
          ),
      ],
    ),
  );
  }
}


/// One «كسر» record in the purchases list; a tap opens it in the scrap form.
class _ScrapCard extends StatelessWidget {
  const _ScrapCard({required this.s, required this.onTap});
  final ScrapPurchase s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      key: ValueKey('scrap-${s.id}'),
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
                Row(
                  children: [
                    Badge2(tr('كسر'), bg: c.soft, fg: c.primaryPress),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(tx('\u2066${f4(s.weight)}\u2069 غ', tr('\u2066{0}\u2069 جم', [f4(s.weight)])), style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                    ),
                    Flexible(child: Badge2(tx('عيار ${s.karat} · \u2066${LocalCur.n2(s.price)}\u2069 ${LocalCur.sym} للغرام', tr('عيار {0} · \u2066{1}\u2069 {2} للجرام', [s.karat, LocalCur.n2(s.price), LocalCur.sym])))),
                  ],
                ),
                Kv(tx('سعر غرام الكسر ${LocalCur.sym}', tr('سعر جرام الكسر {0}', [LocalCur.sym])), LocalCur.n2(s.price)),
                Kv(tr('إجمالي الكسر {0}', [LocalCur.sym]), LocalCur.n2(s.total)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What «كسر» adds to the purchase form (approved preview 2026-12-14), shown
/// faded with example numbers while the tool is locked. Nothing here takes
/// part in any calculation.
class _ScrapLook extends StatelessWidget {
  const _ScrapLook();
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegControl<int>(
            small: true,
            options: [(0, tx('خصم لكل غرام ${LocalCur.sym}', tr('خصم لكل جرام {0}', [LocalCur.sym]))), (1, tr('خصم نسبة %'))],
            selected: 0,
            onChanged: (_) {},
          ),
          TwoCols(
            Field(label: tx('خصم الكسر ${LocalCur.sym} للغرام', tr('خصم الكسر {0} للجرام', [LocalCur.sym])), child: const ReadOnlyBox('2')),
            Field(label: tx('سعر غرام الكسر ${LocalCur.sym}', tr('سعر جرام الكسر {0}', [LocalCur.sym])), child: ReadOnlyBox('—')),
          ),
        ],
      );
}
