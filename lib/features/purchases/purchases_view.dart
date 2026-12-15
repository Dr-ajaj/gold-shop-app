/// The شراء segment: month nav + sold-vs-bought comparison, «+ شراء جديد»,
/// the purchase form, and purchases grouped by day (renderBuy / openPForm).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_cap.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart';
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import 'purchases_providers.dart';

class PurchasesView extends ConsumerWidget {
  const PurchasesView({super.key, required this.formKey});
  final GlobalKey formKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(purchaseFormProvider);
    final ym = ref.watch(buyMonthProvider);
    final cur = ref.watch(todayProvider.select((d) => d.substring(0, 7)));
    final sales = ref.watch(monthSalesProvider(ym)).value ?? const <Sale>[];
    final purch = ref.watch(monthPurchasesProvider(ym)).value ?? const <Purchase>[];
    final cmp = monthCompare(sales.where((s) => s.counts).map((s) => s.monthSale), purch.map((p) => p.input), ym);
    final m = ref.read(buyMonthProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GCard(
          semanticsLabel: 'الشهر',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    NavArrow(glyph: '›', label: 'الشهر السابق', onTap: () => m.set(shiftYm(ym, -1))),
                    const SizedBox(width: 4),
                    Expanded(
                      child: PickerBox(
                        text: monthLabel(ym),
                        numeric: false,
                        semanticsLabel: 'الشهر',
                        onTap: () async {
                          final x = await pickMonth(context, ym, max: cur);
                          if (x != null) m.set(x);
                        },
                      ),
                    ),
                    const SizedBox(width: 4),
                    NavArrow(
                      glyph: '‹',
                      label: 'الشهر التالي',
                      enabled: ym.compareTo(cur) < 0,
                      onTap: () => m.set(shiftYm(ym, 1)),
                    ),
                  ],
                ),
              ),
              _CompareSummary(c: cmp),
            ],
          ),
        ),
        if (form == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: SnowCap(
              seed: 'newPurchase',
              radius: 24,
              child: PillButton(
                label: '+ شراء جديد',
                onPressed: () {
                  ref.read(purchaseFormProvider.notifier).open(const PurchaseFormRequest());
                  _reveal(formKey);
                },
              ),
            ),
          ),
        if (form != null && !isDesktopLayout(context)) PurchaseFormCard(key: formKey, request: form),
        _PurchaseList(list: purch, formKey: formKey),
      ],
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
        ? 'اشتريت وزناً أكبر من المباع — مكسب من فرق التعويض'
        : c.diff < -1e-9
        ? 'الوزن المشترى لم يعوّض كامل الوزن المباع'
        : 'الوزن المشترى يساوي الوزن المباع';
    return StatGrid(
      key: const ValueKey('buySummary'),
      tiles: [
        StatTile(
          wide: true,
          hero: true,
          label: 'الربح الإضافي من فرق التعويض (غرام)',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NetText(c.extra, text: sg(c.extra)),
              Padding(padding: const EdgeInsets.only(top: 4), child: SmallText(st, size: 12)),
            ],
          ),
        ),
        StatTile(label: 'الوزن المباع (غ)', value: f4(c.soldW)),
        StatTile(label: 'الوزن المشترى (غ)', value: f4(c.boughtW)),
        StatTile(wide: true, label: 'فرق الوزن (غ)', value: sg(c.diff)),
        StatTile(label: 'المقبوض من المبيعات \$', value: f2(c.received)),
        StatTile(label: 'قيمة المشتريات \$', value: f2(c.boughtV)),
        StatTile(wide: true, label: 'متوسط سعر شراء الغرام \$', value: c.avg == null ? '—' : f4(c.avg)),
        StatTile(
          wide: true,
          label: 'عدد العمليات',
          child: SmallText('${fCount(c.salesCount)} بيع · ${fCount(c.purchCount)} شراء', size: 12),
        ),
      ],
    );
  }
}

class _PurchaseList extends ConsumerWidget {
  const _PurchaseList({required this.list, required this.formKey});
  final List<Purchase> list;
  final GlobalKey formKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    if (ref.watch(numbersMaskedProvider)) return const HiddenDataCard();
    if (list.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24, horizontal: 8),
        child: Center(child: SmallText('لا توجد عمليات شراء في هذا الشهر', size: 16)),
      );
    }
    final by = <String, List<Purchase>>{};
    for (final p in list) {
      (by[p.date] ??= []).add(p);
    }
    final days = by.keys.toList()..sort((a, b) => b.compareTo(a));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in days) ...[
          Builder(
            builder: (_) {
              final g = by[d]!
                ..sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)));
              final w = g.fold(0.0, (a, x) => a + x.weight);
              return Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
                child: SmallText('${dayNameAr(d)} \u2066$d\u2069 · ${fCount(g.length)} شراء · \u2066${f4(w)}\u2069 غ', size: 12, bold: true),
              );
            },
          ),
          for (final p in by[d]!)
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
                          '\u2066${f4(p.weight)}\u2069 غ',
                          style: TextStyle(fontWeight: FontWeight.w700, color: c.text),
                        ),
                      ),
                      Flexible(child: Badge2('عيار ${p.karat} · \u2066${f2(p.price)}\u2069 \$ للغرام')),
                    ],
                  ),
                  Kv('سعر الغرام \$', f2(p.price)),
                  Kv('الإجمالي \$', f2(p.total.isFinite ? p.total : p.price * p.weight)),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TwoCols(
                      PillButton(
                        label: 'تعديل',
                        kind: BtnKind.ghost,
                        small: true,
                        onPressed: () {
                          ref.read(purchaseFormProvider.notifier).open(PurchaseFormRequest(p));
                          _reveal(formKey);
                        },
                      ),
                      PillButton(
                        label: 'حذف',
                        kind: BtnKind.danger,
                        small: true,
                        onPressed: () async {
                          final ok = await askConfirm(
                            context,
                            title: 'حذف الشراء',
                            message: 'هل تريد حذف عملية الشراء هذه؟',
                            okText: 'حذف',
                            danger: true,
                          );
                          if (!ok) return;
                          try {
                            await ref.read(purchasesRepoProvider).delete(p.id);
                            if (context.mounted) showToast(context, 'تم الحذف ✓');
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
  late String _date;
  late int _karat;
  final _price = TextEditingController();
  final _weight = TextEditingController();
  String? _customerId;
  bool _auto = true;

  /// The locked «كسر» option was tapped: show its one-line note.
  bool _scrapLockedTap = false;
  String _err = '';
  final _tick = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    final p = _editing;
    final today = ref.read(clockProvider).today(); // fresh, not a cached day
    final ym = ref.read(buyMonthProvider);
    _date = p?.date ?? (ym == today.substring(0, 7) ? today : '$ym-01');
    _karat = p?.karat ?? ref.read(selKaratProvider);
    _auto = p == null;
    _customerId = p?.customerId;
    if (p != null) {
      _price.text = jsNum(p.price);
      _weight.text = jsNum(p.weight);
    } else {
      _autoPrice();
    }
    _price.addListener(() => _tick.value++);
    _weight.addListener(() => _tick.value++);
  }

  @override
  void dispose() {
    _price.dispose();
    _weight.dispose();
    _tick.dispose();
    super.dispose();
  }

  /// Karat buy price of today, else the last purchase price.
  void _autoPrice() {
    if (_editing != null || !_auto) return;
    final ps = ref.read(pricesStateProvider).value;
    double? v = ps?.usdPerGram(_karat, Side.buy);
    if (v == null) {
      final all = [...?ref.read(allPurchasesProvider).value]
        ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
      v = (all.where((p) => p.date == _date).firstOrNull ?? all.firstOrNull)?.price;
    }
    _price.text = v == null ? '' : jsNum(v);
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    final price = parseNum(_price.text), weight = parseNum(_weight.text);
    String? e;
    if (_date.isEmpty) {
      e = 'اختر التاريخ';
    } else if (!(price > 0)) {
      e = 'أدخل سعر غرام الذهب';
    } else if (!(weight > 0)) {
      e = 'أدخل الوزن المشترى';
    }
    if (e != null) {
      setState(() => _err = e!);
      return;
    }
    final repo = ref.read(purchasesRepoProvider);
    try {
      final old = _editing;
      if (old == null) {
        await repo.add(Purchase.create(date: _date, karat: _karat, price: price, weight: weight, customerId: _customerId));
      } else {
        await repo.update(
          old.copyWith(
            date: _date,
            karat: _karat,
            price: price,
            weight: weight,
            total: purchaseTotal(price, weight),
            customerId: () => _customerId,
          ),
        );
      }
    } on DataException catch (x) {
      setState(() => _err = x.messageAr);
      return;
    }
    if (!mounted) return;
    ref.read(buyMonthProvider.notifier).set(_date.substring(0, 7));
    showToast(context, 'تم الحفظ ✓');
    ref.read(purchaseFormProvider.notifier).close();
  }

  @override
  Widget build(BuildContext context) => GCard(
    semanticsLabel: 'نموذج الشراء',
    title: _editing == null ? 'شراء جديد' : 'تعديل عملية شراء',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Tool الكسر (step 2): the option shows now; the calculation above
        // stays as it is. Locked until the developer opens it for the shop.
        if (_editing == null) ...[
          SegControl<bool>(
            small: true,
            semanticsLabel: 'نوع الشراء',
            options: const [(false, 'دهب عادي'), (true, 'كسر')],
            selected: false,
            locked: {if (!ref.watch(featureOpenProvider(ToolKeys.scrap))) true},
            onLockedTap: (_) => setState(() => _scrapLockedTap = true),
            onChanged: (scrap) {
              if (scrap) showToast(context, 'الكسر جاي بالتحديث الجاي');
            },
          ),
          if (_scrapLockedTap) ...[
            const LockedToolNote('الكسر مقفول لهالمحل. هاد شكلو بس.'),
            const LockedLook(message: 'الكسر مقفول لهالمحل', child: _ScrapLook()),
            const SizedBox(height: 12),
          ],
        ],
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
            label: 'العيار',
            child: SelectBox<int>(
              value: _karat,
              numeric: true,
              semanticsLabel: 'العيار',
              items: [for (final k in formKarats) (k, '$k')],
              onChanged: (k) => setState(() {
                _karat = k;
                _auto = true;
                _autoPrice();
              }),
            ),
          ),
          Field(
            label: 'سعر غرام الذهب \$',
            child: AppInput(
              controller: _price,
              numeric: true,
              semanticsLabel: 'سعر غرام الذهب بالدولار',
              onChanged: (_) => _auto = false,
            ),
          ),
        ),
        Field(
          label: 'الوزن المشترى (غ)',
          child: AppInput(controller: _weight, numeric: true, semanticsLabel: 'الوزن المشترى بالغرام'),
        ),
        Field(
          label: 'الزبون (اختياري)',
          child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
        ),
        ValueListenableBuilder(
          valueListenable: _tick,
          builder: (_, _, _) {
            final p = parseNum(_price.text), w = parseNum(_weight.text);
            final ok = p.isFinite && p > 0 && w.isFinite && w > 0;
            return ResultBox(
              child: ok
                  ? HeroBox(
                      label: 'الإجمالي \$ (سعر الغرام × الوزن)',
                      child: NetText(purchaseTotal(p, w), text: f2(purchaseTotal(p, w)), suffix: ''),
                    )
                  : const SmallText('يظهر الإجمالي بعد إدخال السعر والوزن'),
            );
          },
        ),
        ErrText(_err),
        TwoCols(
          PillButton(label: 'حفظ', onPressed: _save),
          PillButton(
            label: 'إلغاء',
            kind: BtnKind.ghost,
            onPressed: () => ref.read(purchaseFormProvider.notifier).close(),
          ),
        ),
      ],
    ),
  );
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
            options: const [(0, 'خصم لكل غرام \$'), (1, 'خصم نسبة %')],
            selected: 0,
            onChanged: (_) {},
          ),
          const TwoCols(
            Field(label: 'خصم الكسر \$ للغرام', child: ReadOnlyBox('2')),
            Field(label: 'سعر غرام الكسر \$', child: ReadOnlyBox('—')),
          ),
        ],
      );
}
