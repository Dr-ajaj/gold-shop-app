/// «أسعار اليوم»: the small live price button beside «+ زبون». It opens a table
/// of the karats; the ticked ones go to the customer as a picture.
library;

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/export/file_delivery.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart' show showAppSheet, showToast;

class PriceKaratsNotifier extends Notifier<Set<int>> {
  @override
  Set<int> build() => const {21, 18};
  void toggle(int k) => state = state.contains(k) ? ({...state}..remove(k)) : {...state, k};
}

/// The karats that are sent (kept while the app is open).
final priceKaratsProvider = NotifierProvider<PriceKaratsNotifier, Set<int>>(PriceKaratsNotifier.new);

String _money(double? usd) => usd == null ? '—' : LocalCur.n2(usd);

/// Without a trailing «.00», so the small button stays narrow.
String _short(String s) => s.endsWith('.00') ? s.substring(0, s.length - 3) : s;

/// The ticked karats, highest first, that have a price.
List<(int, double, double)> _rows(PricesState? ps, Iterable<int> ks) => [
  for (final k in karats)
    if (ks.contains(k))
      if (ps?.usdPerGram(k, Side.sell) case final double sell)
        if (ps?.usdPerGram(k, Side.buy) case final double buy) (k, sell, buy),
];

class PriceTodayButton extends ConsumerWidget {
  const PriceTodayButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final ps = ref.watch(pricesStateProvider).value;
    final rows = _rows(ps, ref.watch(priceKaratsProvider)).take(2).toList();
    final ink = TextStyle(fontFamily: AppFonts.numbers, fontFamilyFallback: const [AppFonts.body], fontSize: 11, height: 1.2, fontWeight: FontWeight.w700, color: c.value);
    final shop = ref.watch(shopConfigProvider);
    return Semantics(
      button: true,
      label: tr('أسعار اليوم'),
      child: InkWell(
        key: const ValueKey('priceToday'),
        borderRadius: BorderRadius.circular(999),
        onTap: () => showAppSheet<void>(context, title: tr('أسعار اليوم'), builder: (_) => const PriceTodaySheet()),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.primary)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // A tiny copy of the picture: the shop's mark and today's numbers.
              if (shop.logoName)
                Icon(Icons.diamond_outlined, size: 18, color: c.primary)
              else
                SizedBox(
                  width: 24,
                  height: 24,
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: .62,
                      child: Image.asset(shop.logoAsset, fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.diamond_outlined, size: 18, color: c.primary)),
                    ),
                  ),
                ),
              const SizedBox(width: 7),
              if (rows.isEmpty)
                Text(shop.logoName ? '' : '—', style: ink)
              else
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final r in rows) Text('${r.$1}  ·  ${_short(_money(r.$2))}', textDirection: TextDirection.ltr, style: ink)],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PriceTodaySheet extends ConsumerStatefulWidget {
  const PriceTodaySheet({super.key});
  @override
  ConsumerState<PriceTodaySheet> createState() => _PriceTodaySheetState();
}

class _PriceTodaySheetState extends ConsumerState<PriceTodaySheet> {
  final _card = GlobalKey();
  bool _picture = false;
  bool _busy = false;

  Future<void> _send() async {
    setState(() {
      _picture = true;
      _busy = true;
    });
    try {
      // The logo must be decoded before the picture is taken.
      final shop = ref.read(shopConfigProvider);
      if (!shop.logoName) await precacheImage(AssetImage(shop.logoAsset), context, onError: (_, _) {});
      await WidgetsBinding.instance.endOfFrame;
      final box = _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await ref.read(fileDeliveryProvider).deliver(bytes: png!.buffer.asUint8List(), filename: 'prices.png', mime: 'image/png');
    } catch (_) {
      if (mounted) showToast(context, tr('تعذّر إرسال الصورة'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final ps = ref.watch(pricesStateProvider).value;
    final picked = ref.watch(priceKaratsProvider);
    final shop = ref.watch(shopConfigProvider);
    final today = ref.watch(clockProvider).today();
    final fx = ps?.fx?.pick(ps.convSide);
    final number = TextStyle(fontFamily: AppFonts.numbers, fontFamilyFallback: const [AppFonts.body], fontSize: 17, fontWeight: FontWeight.w700, color: c.value);
    Widget line(Widget lead, Widget karat, Widget sell, Widget buy) => Row(
      children: [
        SizedBox(width: 34, child: Center(child: lead)),
        Expanded(flex: 2, child: Center(child: karat)),
        Expanded(flex: 3, child: Center(child: sell)),
        Expanded(flex: 3, child: Center(child: buy)),
      ],
    );
    Text head(String t) => Text(t, style: TextStyle(fontSize: 12, color: c.label));
    Widget table(Iterable<int> ks, {required bool ticks}) => Column(
      children: [
        line(const SizedBox(), head(tr('العيار')), head(tr('مبيع')), head(tr('شراء'))),
        const SizedBox(height: 4),
        for (final k in ks)
          InkWell(
            key: ticks ? ValueKey('karat$k') : null,
            onTap: ticks ? () => ref.read(priceKaratsProvider.notifier).toggle(k) : null,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: ticks && picked.contains(k) ? c.soft : null,
                border: Border(bottom: BorderSide(color: c.line, width: .5)),
              ),
              child: line(
                ticks
                    ? Icon(picked.contains(k) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 22, color: c.primary)
                    : const SizedBox(),
                Text('$k', style: number),
                Text(_money(ps?.usdPerGram(k, Side.sell)), style: number),
                Text(_money(ps?.usdPerGram(k, Side.buy)), style: number),
              ),
            ),
          ),
      ],
    );
    final foot = Column(
      children: [
        // A riyal shop quotes no lira rate.
        if (fx != null && !LocalCur.saudi)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                Expanded(child: Text(tr('سعر الدولار'), style: TextStyle(fontSize: 14, color: c.value))),
                Text(tr('{0} ل.س', [f2(fx)]), style: number),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Text(tr('الأسعار: {0} للغرام', [LocalCur.sym]), style: TextStyle(fontSize: 11, color: c.label)),
      ],
    );
    final date = Text(Terms.english ? today : '${dayNameAr(today)} $today', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.label));
    final available = [for (final k in karats) if (ps?.usdPerGram(k, Side.sell) != null) k];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_picture)
          RepaintBoundary(
            key: _card,
            // A solid ground: a see-through corner shows black in WhatsApp.
            child: ColoredBox(color: c.card, child: Container(
              margin: const EdgeInsets.all(6),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(20), border: Border.all(color: c.primary, width: 2)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!shop.logoName) SizedBox(height: 96, child: Image.asset(shop.logoAsset, errorBuilder: (_, _, _) => const SizedBox())),
                  if (shop.logoName) Text(shop.appName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 6),
                  date,
                  const SizedBox(height: 10),
                  table([for (final r in _rows(ps, picked)) r.$1], ticks: false),
                  foot,
                ],
              ),
            )),
          )
        else ...[
          date,
          const SizedBox(height: 8),
          if (available.isEmpty)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(tr('لا توجد أسعار بعد'), style: TextStyle(color: c.label))))
          else ...[table(available, ticks: true), foot],
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('priceSend'),
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2F6B4F), foregroundColor: Colors.white, minimumSize: const Size.fromHeight(52), shape: const StadiumBorder()),
          onPressed: _busy || _rows(ps, picked).isEmpty ? null : _send,
          icon: const Icon(Icons.send_rounded, size: 20),
          label: Text(tr('إرسال عبر واتساب'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ),
        if (_picture)
          TextButton(onPressed: () => setState(() => _picture = false), child: Text(tr('رجوع'))),
        const SizedBox(height: 8),
      ],
    );
  }
}
