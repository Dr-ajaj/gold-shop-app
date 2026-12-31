/// The بيع segment: summary (يومي / شهري), «+ بيع جديد», the form, the list.
library;

import 'package:gold_shop_app/features/sales/voice/voice_mic.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/finger_pager.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_cap.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart' show saudiModeProvider;
import 'package:material_ui/material_ui.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../sales_providers.dart';
import 'package:gold_shop_app/features/export/invoice_image.dart';
import 'drafts_card.dart';
import 'period_chips.dart' show periodChipsShownProvider;
import 'sale_card.dart';
import 'sale_form.dart';
import 'ui.dart';

/// Optional «تصدير السجل» block under the summary (owned by the export
/// feature; it overrides this provider to plug its button in).
final homeExportSlotProvider = Provider<WidgetBuilder?>((ref) => null);

class SalesView extends StatelessWidget {
  const SalesView({super.key, required this.scrollToTop, required this.formKey});

  /// Called after a day row is tapped (prototype scrolls the page to the top).
  final VoidCallback scrollToTop;

  /// Key of the form card, to scroll it into view when opened.
  final GlobalKey formKey;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SalesSummaryCard(),
      SalesListPane(scrollToTop: scrollToTop, formKey: formKey),
    ],
  );
}

/// «الملخص» card: يومي / شهري, the day or month picker, the totals.
class SalesSummaryCard extends ConsumerWidget {
  const SalesSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exportSlot = ref.watch(homeExportSlotProvider);
    return SnowCap(
      seed: 'summaryCard',
      child: GCard(
        semanticsLabel: tr('الملخص'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ModeAndSummary(),
            if (exportSlot != null) exportSlot(context),
          ],
        ),
      ),
    );
  }
}

/// «+ بيع جديد», the inline form (phones; a dialog on desktop) and the list.
class SalesListPane extends ConsumerWidget {
  const SalesListPane({super.key, required this.scrollToTop, required this.formKey});
  final VoidCallback scrollToTop;
  final GlobalKey formKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final form = ref.watch(saleFormProvider);
    final canAdd = ref.watch(currentRoleProvider.select((r) => r?.canAddSales ?? false));
    final inline = !isDesktopLayout(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (form == null && canAdd)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: SnowCap(
              seed: 'newSale',
              radius: 24,
              child: Row(
                children: [
                  Expanded(child: PillButton(
                label: tr('+ بيع جديد'),
                onPressed: () {
                  ref.read(saleFormProvider.notifier).open(const SaleFormRequest.create());
                  _reveal(formKey);
                },
              )),
                  if (ref.watch(featureOpenProvider(Features.voiceSale))) ...[
                    const SizedBox(width: 10),
                    VoiceMic(
                      onSale: (v) {
                        ref.read(saleFormProvider.notifier).open(SaleFormRequest.create(voice: v));
                        _reveal(formKey);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        const BasketInvoiceBar(),
        // Each request gets its own form: «تعديل» while another one is open
        // must not keep that one's fields.
        if (form != null && inline)
          KeyedSubtree(key: formKey, child: SaleFormCard(key: ObjectKey(form), request: form)),
        DraftsCard(onOpened: () => _reveal(formKey)),
        _SalesList(scrollToTop: scrollToTop, formKey: formKey),
      ],
    );
  }
}

/// Scrolls the (about to be built) form into view.
void _reveal(GlobalKey key) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final ctx = key.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  });
}

/// يومي / شهري, and under it what the open one shows; the finger moves
/// between the two (Saudi app).
class _ModeAndSummary extends ConsumerWidget {
  const _ModeAndSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(saleModeProvider);
    final periodChips = ref.watch(periodChipsShownProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegControl<SaleMode>(
          small: true,
          semanticsLabel: tr('نوع الملخص'),
          options: [(SaleMode.day, tr('يومي')), (SaleMode.month, tr('شهري'))],
          selected: mode,
          onChanged: ref.read(saleModeProvider.notifier).set,
        ),
        FingerPager(
          key: const ValueKey('summaryPager'),
          enabled: ref.watch(saudiModeProvider),
          clip: true,
          gap: 16,
          index: mode.index,
          count: SaleMode.values.length,
          onChanged: (i) => ref.read(saleModeProvider.notifier).set(SaleMode.values[i]),
          builder: (_, i) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            // Saudi app: the date sits in the header ([PeriodChips]).
            children: [if (!periodChips) _Picker(SaleMode.values[i]), _Summary(SaleMode.values[i])],
          ),
        ),
      ],
    );
  }
}

class _Picker extends ConsumerWidget {
  const _Picker(this.mode);
  final SaleMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(selDateProvider);
    final today = ref.watch(todayProvider);
    final isDay = mode == SaleMode.day;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Field(
          label: isDay ? tr('اليوم') : tr('الشهر'),
          below: LiveText(isDay ? dayNameAr(d) : ''),
          child: isDay
              ? PickerBox(
                  text: d,
                  icon: Icons.calendar_today_outlined,
                  semanticsLabel: tr('اليوم'),
                  onTap: () async {
                    final x = await pickDay(
                      context,
                      d,
                      dayCounts: saleDayCounts(ref.read(monthSalesProvider(d.substring(0, 7))).value ?? const []),
                      loadMonthCounts: (ym) async => saleDayCounts(await ref.read(monthSalesProvider(ym).future)),
                    );
                    if (x != null) ref.read(selDateProvider.notifier).set(x);
                  },
                )
              : PickerBox(
                  text: monthLabel(d.substring(0, 7)),
                  numeric: false,
                  semanticsLabel: tr('الشهر'),
                  onTap: () async {
                    final ym = await pickMonth(context, d.substring(0, 7), max: today.substring(0, 7));
                    if (ym != null) ref.read(selDateProvider.notifier).set(ym == today.substring(0, 7) ? today : '$ym-01');
                  },
                ),
        ),
      ],
    );
  }
}

/// `summaryHTML`
class _Summary extends ConsumerWidget {
  const _Summary(this.mode);
  final SaleMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = totals(ref.watch(modeSalesProvider(mode)).where((s) => s.counts).map((s) => s.input));
    return StatGrid(
      key: const ValueKey('salesSummary'),
      tiles: [
        StatTile(
          wide: true,
          hero: true,
          label: tx('صافي الربح (غرام)', 'صافي الربح (جرام)'),
          child: NetText(t.net, key: const ValueKey('summaryNet')),
        ),
        StatTile(label: tr('عدد العمليات'), value: fCount(t.count)),
        StatTile(label: tx('الوزن الكلي (غ)', 'الوزن الإجمالي (جم)'), value: fw(t.weight)),
        StatTile(wide: true, child: SmallText(weightWords(t.weight), color: Theme.of(context).colorScheme.onSurface)),
        StatTile(label: tr('المستلم {0}', [LocalCur.sym]), value: LocalCur.n2(t.received)),
        StatTile(label: tx('قيمة الدهب ${LocalCur.sym}', tr('قيمة الذهب {0}', [LocalCur.sym])), value: LocalCur.n2(t.base)),
        StatTile(label: tr('الربح الإجمالي {0}', [LocalCur.sym]), value: LocalCur.n2(t.profit)),
        StatTile(label: tx('الربح الإجمالي (غ)', 'الربح الإجمالي (جم)'), value: f4(t.grossGrams)),
        StatTile(wide: true, label: tx('أجور الورشة الإجمالية (غ)', 'أجور الورشة الإجمالية (جم)'), value: f4(t.feeGrams)),
      ],
    );
  }
}

class _SalesList extends ConsumerWidget {
  const _SalesList({required this.scrollToTop, required this.formKey});
  final VoidCallback scrollToTop;
  final GlobalKey formKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(saleModeProvider);
    final list = ref.watch(scopeSalesProvider);
    final role = ref.watch(currentRoleProvider);
    final canEdit = role?.canEditSales ?? false;
    final canDelete = role?.canDeleteSales ?? false;
    final openId = ref.watch(openSaleCardProvider);
    if (ref.watch(numbersMaskedProvider)) return const HiddenDataCard();
    if (mode == SaleMode.day) {
      if (list.isEmpty) return _Empty(tr('لا توجد عمليات في هذا اليوم'));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in list)
            SaleCard(
              key: ValueKey(s.id),
              sale: s,
              expanded: openId == s.id,
              onTap: () => ref.read(openSaleCardProvider.notifier).toggle(s.id),
              onEdit: canEdit
                  ? () {
                      ref.read(saleFormProvider.notifier).open(SaleFormRequest.edit(s));
                      _reveal(formKey);
                    }
                  : null,
              onDelete: canDelete ? () => _delete(context, ref, s) : null,
            ),
        ],
      );
    }
    final by = <String, List<Sale>>{};
    for (final s in list) {
      (by[s.date] ??= []).add(s);
    }
    final days = by.keys.toList()..sort((a, b) => b.compareTo(a));
    if (days.isEmpty) return _Empty(tr('لا توجد عمليات في هذا الشهر'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final d in days)
          DayRow(
            key: ValueKey(d),
            date: d,
            t: totals(by[d]!.where((s) => s.counts).map((s) => s.input)),
            onTap: () {
              ref.read(selDateProvider.notifier).set(d);
              ref.read(saleModeProvider.notifier).set(SaleMode.day);
              scrollToTop();
            },
          ),
      ],
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Sale s) async {
    final ok = await askConfirm(
      context,
      title: tr('حذف العملية'),
      message: tr('هل تريد حذف هذه العملية؟'),
      okText: tr('حذف'),
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(salesRepoProvider).delete(s.id);
      if (ref.read(saleFormProvider)?.editing?.id == s.id) ref.read(saleFormProvider.notifier).close();
      if (context.mounted) showToast(context, tr('تم الحذف ✓'));
    } on DataException catch (e) {
      if (context.mounted) showToast(context, e.messageAr);
    }
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
    child: SmallText(text, size: 16).withCenter(),
  );
}

extension on SmallText {
  Widget withCenter() => Center(child: this);
}

/// After a multi-piece sale: one invoice for all pieces, or one per piece.
class BasketInvoiceBar extends ConsumerWidget {
  const BasketInvoiceBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sales = ref.watch(lastBasketProvider);
    if (sales.length < 2) return const SizedBox.shrink();
    Future<void> run(Future<void> Function() f) async {
      try {
        await f();
      } on Object catch (e) {
        if (context.mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(sendErrorText(e))));
      }
    }

    return GCard(
      semanticsLabel: tr('فواتير السلة'),
      title: tr('تم بيع {0} قطع', [sales.length]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TwoCols(
            SendLock(child: PillButton(
              label: tr('فاتورة واحدة للكل'),
              kind: BtnKind.wa,
              onPressed: NumMask.on ? null : () => run(() => shareBasketInvoice(ref, sales)),
            )),
            SendLock(child: PillButton(
              label: tr('فواتير منفصلة'),
              kind: BtnKind.ghost,
              onPressed: NumMask.on
                  ? null
                  : () => run(() async {
                        for (final s in sales) {
                          await shareSaleInvoice(ref, s);
                        }
                      }),
            )),
          ),
          const SizedBox(height: 8),
          PillButton(label: tr('تم'), kind: BtnKind.ghost, small: true, onPressed: () => ref.read(lastBasketProvider.notifier).clear()),
        ],
      ),
    );
  }
}
