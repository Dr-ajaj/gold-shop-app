/// «أسعار اليوم» card: karat pill + gram buy/sell in $ with SYP ≈ (Telegram
/// rate), the dollar row, manual override and refresh. No source / last-update
/// lines (the owner asked to drop them).
library;

import 'package:gold_shop_app/core/layout/direction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/theme/seasonal/snow_cap.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../sales_providers.dart';
import 'ui.dart';


class PricesCard extends ConsumerWidget {
  const PricesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final ps = ref.watch(pricesStateProvider).value;
    final karat = ref.watch(selKaratProvider);
    final mode = ref.watch(liraModeProvider);
    final canEdit = ref.watch(currentRoleProvider.select((r) => r?.canEditPrices ?? false));
    // Plan without automatic prices (`auto_prices` closed): no refresh, the
    // prices are typed by hand through «تعديل يدوي».
    final auto = ref.watch(featureOpenProvider(Features.autoPrices));
    final p = ps?.gram(karat);
    // The Saudi sample shows no Syrian lira lines.
    ref.watch(displayCurrencyProvider);
    final saudi = LocalCur.saudi;
    final fx = ps?.fx;
    // Prices already shown in the display currency need no second line.
    final conv = LocalCur.showcase ? null : fx?.pick(ps!.convSide);
    final fxUnit = saudi ? _dollarUnit : null;
    // Syrian pound on the Saudi base: the lira sits beside each number, small
    // (owner, 2026-12-28), so the dollar row's labels carry no unit.
    final liraSide = HomeShop.saudi && !AppMarket.saudi && fxUnit == null;
    final unit = fxUnit != null ? fxUnit.$1 : mode == LiraMode.oldLira ? tr('ل.س قديمة') : tr('ل.س جديدة');
    // «إظهار السعر التقريبي بالدولار» (prices settings; on unless switched off).
    final usdHint = ref.watch(shopSettingsProvider.select((s) => s.value?.showUsdHint ?? true));
    return SnowCap(
      seed: 'pricesCard',
      child: GCard(
        semanticsLabel: tr('أسعار اليوم'),
        title: tr('أسعار اليوم'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canEdit) ...[
              IconCircleButton(
                icon: Icons.edit_outlined,
                label: tr('تعديل يدوي'),
                onTap: ps == null ? null : () => openPriceEdit(context, ref, ps),
              ),
              if (auto) const SizedBox(width: 8),
            ],
            if (auto) _RefreshButton(loading: ps?.loading ?? false),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PRow(
              onTap: ps == null ? null : () => openKaratPicker(context, ref),
              semanticsLabel: tr('اختيار العيار'),
              pill: _KPill(label: tr('عيار {0}', [karat]), chevron: true),
              a: _PriceValue(k: tx('شراء / غ', 'شراء / جم'), usd: p?.usdBuy, syp: LocalCur.showcase ? null : p?.sypBuy, conv: conv, mode: mode, usdHint: usdHint),
              b: _PriceValue(k: tx('مبيع / غ', 'بيع / جم'), usd: p?.usdSell, syp: LocalCur.showcase ? null : p?.sypSell, conv: conv, mode: mode, usdHint: usdHint),
            ),
            _PRow(
              pill: _KPill(label: tr('الدولار'), usd: true),
              a: _FxValue(k: liraSide ? tr('شراء') : tr('شراء ({0})', [unit]), v: fxUnit != null ? fxUnit.$2 : fx?.buy, mode: mode, sar: saudi, lira: liraSide),
              b: _FxValue(k: liraSide ? tx('مبيع', 'بيع') : tx('مبيع ($unit)', tr('بيع ({0})', [unit])), v: fxUnit != null ? fxUnit.$3 : fx?.sell, mode: mode, sar: saudi, lira: liraSide),
            ),
            if (ps != null && !ps.hasPrices) SmallText(tx('لا توجد أسعار محفوظة بعد', 'لا توجد أسعار محفوظة بعد'), color: c.label),
            if (ps?.fallbackNotice != null) SmallText(ps!.fallbackNotice!, key: const ValueKey('fxFallback'), color: c.label),
          ],
        ),
      ),
    );
  }
}

/// Warning banner of the page (shown when a source changed its format).
class SiteWarnBanner extends ConsumerStatefulWidget {
  const SiteWarnBanner({super.key});
  @override
  ConsumerState<SiteWarnBanner> createState() => _SiteWarnBannerState();
}

class _SiteWarnBannerState extends ConsumerState<SiteWarnBanner> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    final ps = ref.watch(pricesStateProvider).value;
    ref.listen(pricesStateProvider.select((s) => s.value?.formatChanged ?? false), (prev, next) {
      if (next && prev != true) setState(() => _hidden = false);
    });
    if (ps == null || !ps.formatChanged || _hidden) return const SizedBox.shrink();
    final fails = [
      if (ps.goldStatus == SourceStatus.formatChanged) tx('الذهب (الليرة اليوم)', 'أسعار الذهب'),
      if (ps.fxStatus == SourceStatus.formatChanged) tx('الصرف', 'سعر الصرف'),
    ];
    const fg = Color(0xFF6B2E1F);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF3E3D6),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFD9B9A2), width: .5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${PricesState.formatChangedMessage}\n',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text:
                          tx('تعذّرت قراءة ${fails.join(' و')}، وأبقينا على آخر سعر محفوظ. يمكنك إدخاله يدوياً حتى يصل التحديث.', tr('تعذّرت قراءة {0}، وتم الإبقاء على آخر سعر محفوظ. يمكنك إدخال الأسعار يدوياً إلى حين وصول التحديث.', [fails.join(tr(' و'))])),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 14, color: fg),
              ),
            ),
            const SizedBox(width: 10),
            Semantics(
              button: true,
              label: tr('إخفاء'),
              excludeSemantics: true,
              child: InkResponse(
                onTap: () => setState(() => _hidden = true),
                child: Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: fg.withValues(alpha: .1), shape: BoxShape.circle),
                  child: const Text('×', style: TextStyle(fontSize: 18, color: fg, height: 1)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RefreshButton extends ConsumerStatefulWidget {
  const _RefreshButton({required this.loading});
  final bool loading;
  @override
  ConsumerState<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends ConsumerState<_RefreshButton> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didUpdateWidget(_RefreshButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  void _sync() {
    if (!mounted) return;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.loading && !reduce) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
      _spin.value = 0;
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (widget.loading) return;
    final svc = ref.read(pricesServiceProvider);
    await svc.refresh();
    if (!mounted) return;
    final s = svc.current;
    if (s.goldStatus == SourceStatus.offline || s.fxStatus == SourceStatus.offline) {
      showToast(context, tx('لا يوجد اتصال — أبقينا على آخر أسعار محفوظة', 'لا يوجد اتصال بالإنترنت — تم الإبقاء على آخر الأسعار المحفوظة'));
    } else if (!s.formatChanged) {
      showToast(context, tr('تم تحديث الأسعار ✓'));
    }
  }

  @override
  Widget build(BuildContext context) => IconCircleButton(
    icon: Icons.refresh_rounded,
    label: widget.loading ? tx('جارٍ تحديث الأسعار', 'جارٍ تحديث الأسعار') : tr('تحديث الأسعار'),
    onTap: _refresh,
    child: RotationTransition(
      turns: ReverseAnimation(_spin),
      child: Icon(Icons.refresh_rounded, size: 18, color: context.shop.value),
    ),
  );
}

/// `.prow`
class _PRow extends StatelessWidget {
  const _PRow({required this.pill, required this.a, required this.b, this.onTap, this.semanticsLabel});
  final Widget pill, a, b;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final body = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          pill,
          const SizedBox(width: 10),
          Expanded(child: a),
          const SizedBox(width: 10),
          Expanded(child: b),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: c.line, width: .5),
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? MergeSemantics(child: body)
            : Semantics(
                button: true,
                hint: semanticsLabel,
                child: InkWell(onTap: onTap, highlightColor: c.soft, child: body),
              ),
      ),
    );
  }
}

/// `.kpill` (dark) / `.kpill.usd` (soft).
class _KPill extends StatelessWidget {
  const _KPill({required this.label, this.usd = false, this.chevron = false});
  final String label;
  final bool usd, chevron;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final fg = usd ? c.value : c.onInk;
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: usd ? c.soft : c.ink,
        borderRadius: BorderRadius.circular(999),
        border: usd ? Border.all(color: c.line, width: .5) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
          if (chevron) ...[const SizedBox(width: 4), Icon(Icons.expand_more_rounded, size: 14, color: fg)],
        ],
      ),
    );
  }
}

/// `.pv` with `priceCell`: «103.00 $» then «≈ 15,939.25 · 1,593,925 قديمة ل.س».
/// [syp] = the authority's official lira gram (shown as is, no «≈»); else USD × [conv].
/// Typical exchange-shop spread around the peg (sample values).
const _sarBuy = 3.74, _sarSell = 3.76;

/// «الدولار» in a Saudi shop: (unit, buy, sell) in the currency chosen in the
/// settings. Riyals while amounts are shown in riyals or in dollars; any other
/// currency has the one rate the amounts are converted with.
(String, double, double) get _dollarUnit => switch (DispCur.cur) {
  DisplayCurrency.sar || DisplayCurrency.usd => (DisplayCurrency.sar.symbol, _sarBuy, _sarSell),
  _ => (DispCur.sym, DispCur.rate, DispCur.rate),
};

/// 3.76, 3.6725, 0.709: a rate below one keeps its third decimal.
String _rateText(double v) => v < 1 ? v.toStringAsFixed(3) : f2(v);

class _PriceValue extends StatelessWidget {
  const _PriceValue({required this.k, required this.usd, required this.conv, required this.mode, this.syp, this.size = 19, this.usdHint = true});
  final String k;
  final double? usd, conv, syp;
  final LiraMode mode;
  final double size;

  /// The small «≈ \$» line under the lira (Saudi base, Syrian pound).
  final bool usdHint;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final official = this.syp;
    final syp = official ?? ((usd != null && conv != null) ? usd! * conv! : null);
    // Syrian pound chosen on the Saudi base (Al-Joud): the lira is the main
    // number and the dollar is the small «≈» line under it (owner, 2026-12-28).
    // Dar Dahab keeps the dollar on top.
    if (HomeShop.saudi && !AppMarket.saudi && syp != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(fontSize: 11, color: c.label, height: 1.2)),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FittedBox(fit: BoxFit.scaleDown, child: _LiraPrice(syp, mode: mode, size: size)),
          ),
          if (usd != null && usdHint)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '≈ ${f2(usd)} \$',
                textDirection: TextDirection.ltr,
                textAlign: startSide,
                style: numberStyle(c, size: 11).copyWith(color: c.label.withValues(alpha: .8), height: 1.4),
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k, style: TextStyle(fontSize: 11, color: c.label, height: 1.2)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FittedBox(fit: BoxFit.scaleDown, child: usd == null || !LocalCur.showcase ? NumText(usd == null ? '—' : LocalCur.money(usd), size: size) : _LocalPrice(usd!, size: size)),
        ),
        if (syp != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              tr('{0}{1} ل.س', [official == null ? '≈ ' : '', liraNumText(syp, mode)]),
              textDirection: TextDirection.ltr,
              textAlign: startSide,
              style: numberStyle(c, size: 11).copyWith(color: c.label.withValues(alpha: .8), height: 1.4),
            ),
          ),
      ],
    );
  }
}

/// The number in full size, its currency small on its left.
class _LocalPrice extends StatelessWidget {
  const _LocalPrice(this.usd, {required this.size});
  final double usd, size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    textDirection: appDirection,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      NumText(LocalCur.n2(usd), size: size),
      const SizedBox(width: 4),
      Text(LocalCur.sym, style: TextStyle(fontSize: size * .55, color: context.shop.label, fontWeight: FontWeight.w500)),
    ],
  );
}

/// The lira number in full size, «ل.س» small on its left (as [_LocalPrice]).
class _LiraPrice extends StatelessWidget {
  const _LiraPrice(this.amount, {required this.mode, required this.size});
  final double amount, size;
  final LiraMode mode;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    textDirection: appDirection,
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      LiraNum(amount, mode: mode, size: size),
      const SizedBox(width: 4),
      Text(tr('ل.س'), style: TextStyle(fontSize: size * .55, color: context.shop.label, fontWeight: FontWeight.w500)),
    ],
  );
}

class _FxValue extends StatelessWidget {
  const _FxValue({required this.k, required this.v, required this.mode, this.sar = false, this.lira = false});
  final bool sar;

  /// The rate with «ل.س» small on its left (Saudi base, Syrian pound).
  final bool lira;
  final String k;
  final double? v;
  final LiraMode mode;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k, style: TextStyle(fontSize: 11, color: c.label, height: 1.2)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: v == null
              ? const NumText('—')
              : sar
              ? NumText(_rateText(v!), size: 18)
              : lira
              ? FittedBox(fit: BoxFit.scaleDown, child: _LiraPrice(v!, mode: mode, size: 18))
              : LiraNum(v!, mode: mode, size: 18),
        ),
      ],
    );
  }
}

/// Karat picker sheet (`openKaratPicker`).
Future<void> openKaratPicker(BuildContext context, WidgetRef ref) async {
  final picked = await showAppSheet<int>(
    context,
    closeButton: false,
    title: tr('اختر العيار'),
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final c = ctx.shop;
        final ps = ref.watch(pricesStateProvider).value;
        final sel = ref.watch(selKaratProvider);
        final mode = ref.watch(liraModeProvider);
        final conv = LocalCur.showcase ? null : ps?.fx?.pick(ps.convSide);
        final usdHint = ref.watch(shopSettingsProvider.select((s) => s.value?.showUsdHint ?? true));
        return Column(
          children: [
            for (final k in karatsWith(ref.watch(karatsEnabledProvider) ?? const {}))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Semantics(
                  button: true,
                  selected: k == sel,
                  child: Material(
                    color: c.bg,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: k == sel ? c.primary : c.line, width: k == sel ? 1.5 : .5),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.of(ctx).pop(k),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            _KPill(label: tr('عيار {0}', [k])),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _PriceValue(
                                k: tr('شراء'),
                                usd: ps?.gram(k)?.usdBuy,
                                syp: LocalCur.showcase ? null : ps?.gram(k)?.sypBuy,
                                conv: conv,
                                mode: mode,
                                size: 16,
                                usdHint: usdHint,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _PriceValue(
                                k: tx('مبيع', 'بيع'),
                                usd: ps?.gram(k)?.usdSell,
                                syp: LocalCur.showcase ? null : ps?.gram(k)?.sypSell,
                                conv: conv,
                                mode: mode,
                                size: 16,
                                usdHint: usdHint,
                              ),
                            ),
                            SizedBox(
                              width: 22,
                              child: Text(
                                k == sel ? '✓' : '',
                                style: TextStyle(color: c.primaryPress, fontWeight: FontWeight.w700, fontSize: 18),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
  if (picked == null) return;
  ref.read(selKaratProvider.notifier).set(picked);
  if (context.mounted) showToast(context, tr('عيار {0} ✓', [picked]));
}

/// Manual price override sheet (`openPriceEdit`).
Future<void> openPriceEdit(BuildContext context, WidgetRef ref, PricesState ps) =>
    showAppSheet<void>(context, title: tr('تعديل الأسعار يدوياً'), builder: (_) => _PriceEditForm(ps: ps));

class _PriceEditForm extends ConsumerStatefulWidget {
  const _PriceEditForm({required this.ps});
  final PricesState ps;
  @override
  ConsumerState<_PriceEditForm> createState() => _PriceEditFormState();
}

class _PriceEditFormState extends ConsumerState<_PriceEditForm> {
  late final Map<int, (TextEditingController, TextEditingController)> _k = {
    for (final k in karats)
      k: (
        TextEditingController(text: _g(widget.ps.gold[k]?.usdBuy)),
        TextEditingController(text: _g(widget.ps.gold[k]?.usdSell)),
      ),
  };
  late final _ub = TextEditingController(text: _s(widget.ps.fx?.buy));
  late final _us = TextEditingController(text: _s(widget.ps.fx?.sell));
  String _err = '';
  bool _busy = false;

  static String _s(double? v) => v == null ? '' : jsNum(v);
  static String _g(double? usd) => usd == null ? '' : LocalCur.input(usd);

  @override
  void dispose() {
    for (final p in _k.values) {
      p.$1.dispose();
      p.$2.dispose();
    }
    _ub.dispose();
    _us.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final gold = <int, KaratPrice>{};
    var bad = false;
    for (final k in karats) {
      final b = LocalCur.parse(_k[k]!.$1.text), s = LocalCur.parse(_k[k]!.$2.text);
      if (!(b > 0 && s > 0)) bad = true;
      gold[k] = KaratPrice(usdBuy: b, usdSell: s);
    }
    final ub = parseNum(_ub.text), us = parseNum(_us.text);
    final editFx = !LocalCur.saudi; // the riyal is pegged
    if (editFx && !(ub > 0 && us > 0)) bad = true;
    if (bad) {
      setState(() => _err = tx('تأكد من أن جميع الأسعار أرقام أكبر من صفر', 'تأكد من أن جميع الأسعار أرقام أكبر من صفر'));
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(pricesServiceProvider).setManual(gold: gold, fx: editFx ? FxRate(buy: ub, sell: us) : null);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(content: Text(tr('تم الحفظ ✓'), textAlign: TextAlign.center)));
    } on DataException catch (e) {
      setState(() {
        _busy = false;
        _err = e.messageAr;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget inp(String label, TextEditingController c) =>
        Field(label: label, child: AppInput(controller: c, numeric: true, semanticsLabel: label));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final k in karats) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
            child: SmallText(tr('عيار {0}', [k]), size: 12, bold: true),
          ),
          TwoCols(inp(tr('شراء {0}', [LocalCur.sym]), _k[k]!.$1), inp(tx('مبيع ${LocalCur.sym}', tr('بيع {0}', [LocalCur.sym])), _k[k]!.$2)),
        ],
        if (!LocalCur.saudi) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(4, 6, 4, 6),
            child: SmallText(tr('الدولار (ل.س جديدة)'), size: 12, bold: true),
          ),
          TwoCols(inp(tr('شراء'), _ub), inp(tx('مبيع', 'بيع'), _us)),
        ],
        ErrText(_err),
        TwoCols(
          PillButton(label: tr('حفظ'), onPressed: _busy ? null : _save),
          PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.of(context).pop()),
        ),
      ],
    );
  }
}
