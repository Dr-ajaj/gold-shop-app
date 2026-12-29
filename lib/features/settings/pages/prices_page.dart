import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../diamond/price_board.dart' show PriceBoardPage;
import '../domain/dates.dart';
import '../widgets/kit.dart';

/// `اليوم 10:00` / `2026-11-04 10:00` / `—`, with `· يدوي` for manual prices.
String freshness(DateTime? at, DateTime now, {bool manual = false}) {
  if (at == null) return '—';
  final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
  final t = sameDay ? tr('اليوم {0}', [hmOf(at)]) : '${ymdOf(at)} ${hmOf(at)}';
  return manual ? tr('{0} · يدوي', [t]) : t;
}

/// The one line of «الأسعار ومصدرها» when the plan has no automatic prices.
String get manualOnlyLine => tx('تُدخل الأسعار يدوياً كل يوم. التحديث التلقائي متاح في النسخة الكاملة.', 'تُدخل الأسعار يدوياً كل يوم. التحديث التلقائي متاح في النسخة الكاملة.');

/// The Syrian metals authority, source of the gold lira price of a Syrian
/// shop on the Saudi base.
String get pmaName => tr('الهيئة العامة لإدارة المعادن الثمينة');

/// «مصدر الأسعار» of a Syrian shop on the Saudi base, in place of the
/// site / Telegram choice.
String get pmaSourceLine => tr('المصدر: {0}', [pmaName]);

/// The authority's short name, for the source pill.
String get pmaShort => tr('هيئة المعادن');

/// The gold source by its full name.
String goldSourceName(GoldSourcePref g) => g == GoldSourcePref.pma ? pmaName : tr('الليرة اليوم');

/// الأسعار ومصدرها.
class PricesPage extends ConsumerStatefulWidget {
  const PricesPage({super.key});

  @override
  ConsumerState<PricesPage> createState() => _PricesPageState();
}

class _PricesPageState extends ConsumerState<PricesPage> {
  bool _howOpen = false;
  bool _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await ref.read(pricesServiceProvider).refresh();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final ps = ref.watch(pricesStateProvider).value ?? const PricesState();
    final prefs = ref.watch(shopSettingsProvider).value ?? const ShopSettings();
    final screenThemes = ref.watch(shopConfigProvider).screenThemes;
    ref.watch(todayProvider); // re-evaluate when the day changes
    final now = ref.watch(clockProvider).now();
    // «تنبيه حركة السعر»: only when the shop's tool is open, owner / manager.
    final alertsOn = ref.watch(featureOpenProvider(Features.priceAlerts)) && (ref.watch(currentRoleProvider)?.canEditSettings ?? false);
    // «تحديث الأسعار التلقائي» (plan): closed → prices are typed by hand.
    final auto = ref.watch(featureOpenProvider(Features.autoPrices));
    // A Syrian shop on the Saudi base, in the lira (Syrian market): the gold
    // lira price comes from the metals authority (server `pma_prices`), the
    // dollar rate from الليرة اليوم; no source to choose, no Telegram.
    final pma = HomeShop.saudi && ref.watch(marketProvider) == Market.syria;
    Future<void> save(ShopSettings s) async {
      try {
        await ref.read(settingsRepoProvider).save(s);
      } on DataException catch (e) {
        if (context.mounted) showToast(context, e.messageAr);
      }
    }

    return SubPage(
      title: tx('الأسعار ومصدرها', 'الأسعار'),
      child: Builder(
        builder: (context) {
          final k21 = ps.gold[21];
          final rate = ps.fx?.pick(prefs.convSide) ?? 0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!auto) ...[
                ShopCard(
                  key: const ValueKey('prManualOnly'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(manualOnlyLine, style: TextStyle(fontSize: 13, color: c.label, height: 1.6)),
                      const SizedBox(height: 12),
                      PillButton(tr('تعديل يدوي'), key: const ValueKey('prManualEdit'), block: true, onPressed: () => _editManually(context, ref, ps)),
                    ],
                  ),
                ),
                ListCard(
                  children: [
                    ListRow(
                      leading: const IconBox(Icons.sell_outlined, gold: true),
                      title: tr('الذهب'),
                      subtitle: freshness(ps.goldUpdatedAt, now, manual: ps.manualGold),
                    ),
                    ListRow(
                      leading: const IconBox(Icons.payments_outlined, gold: true),
                      title: tr('الصرف'),
                      subtitle: freshness(ps.fxUpdatedAt ?? (Terms.saudi ? ps.goldUpdatedAt : null), now, manual: ps.manualFx),
                    ),
                  ],
                ),
              ],
              // Automatic prices (the plan's `auto_prices` open): as before.
              if (auto) ...[
              // The Saudi copy does not name where prices come from.
              if (pma)
                ShopCard(
                  key: const ValueKey('prSourcePma'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CardTitle(tr('مصدر الأسعار')),
                      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(tr('الذهب'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.label))),
                      Seg<GoldSourcePref>(
                        key: const ValueKey('prGoldSource'),
                        small: true,
                        options: [(GoldSourcePref.pma, pmaShort), (GoldSourcePref.spToday, tr('الليرة اليوم'))],
                        value: prefs.goldSource,
                        onChanged: (v) {
                          if (v == prefs.goldSource) return;
                          save(prefs.withGoldSource(v));
                          showToast(context, tr('مصدر الذهب: {0}', [goldSourceName(v)]));
                        },
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(tr('احتياطي: {0}', [goldSourceName(prefs.goldSource == GoldSourcePref.pma ? GoldSourcePref.spToday : GoldSourcePref.pma)]), key: const ValueKey('prGoldBackup'), style: TextStyle(fontSize: 12, color: c.label)),
                      ),
                      const SizedBox(height: 12),
                      Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(tr('الصرف'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.label))),
                      // No dollar rate is read from the authority: الليرة اليوم only.
                      Seg<int>(key: const ValueKey('prFxSource'), small: true, options: [(0, tr('الليرة اليوم'))], value: 0, onChanged: (_) {}),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(tr('الصرف من الليرة اليوم وحدها؛ لا يقرأ التطبيق سعر صرف من الهيئة.'), key: const ValueKey('prFxOnly'), style: TextStyle(fontSize: 12, color: c.label, height: 1.6)),
                      ),
                    ],
                  ),
                )
              else if (!Terms.saudi)
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardTitle(tr('مصدر الأسعار')),
                    Seg<PricesSourcePref>(
                      key: const ValueKey('prSource'),
                      options: [for (final p in PricesSourcePref.values) (p, p.labelAr)],
                      value: prefs.pricesSource,
                      onChanged: (v) {
                        if (v == prefs.pricesSource) return;
                        save(prefs.withPricesSource(v)).then((_) => _refresh());
                        showToast(context, tr('المصدر: {0}', [v.labelAr]));
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('إذا تعذّر المصدر المختار، يجرّب التطبيق الآخر تلقائياً ويعرض ملاحظة صغيرة.'),
                      style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
                    ),
                  ],
                ),
              ),
              ListCard(
                children: [
                  ListRow(
                    leading: const IconBox(Icons.sell_outlined, gold: true),
                    title: pma ? tr('الذهب: {0}', [goldSourceName(prefs.goldSource)]) : tx('الذهب: الليرة اليوم', 'الذهب'),
                    subtitle: pma ? freshness(ps.goldUpdatedAt, now, manual: ps.manualGold) : '${tx('sp-today.com · ', '')}${freshness(ps.goldUpdatedAt, now, manual: ps.manualGold)}',
                    subtitleLtr: !Terms.saudi && !pma,
                    // No link of the authority in the app: no «فتح» button.
                    trailing: Terms.saudi || pma ? null : PillButton(tr('فتح الليرة اليوم'), size: BtnSize.xs, kind: BtnKind.ghost, onPressed: () => launchUrl(Uri.parse('https://sp-today.com'), mode: LaunchMode.externalApplication)),
                  ),
                  ListRow(
                    leading: const IconBox(Icons.payments_outlined, gold: true),
                    title: Terms.saudi ? tr('سعر الصرف') : pma || prefs.pricesSource == PricesSourcePref.site ? tr('الصرف: الليرة اليوم') : tr('الصرف: قناة الليرة الآن'),
                    subtitle: '${Terms.saudi ? '' : '${pma || prefs.pricesSource == PricesSourcePref.site ? 'sp-today.com' : 't.me/sy2naw'} · '}${freshness(ps.fxUpdatedAt ?? (Terms.saudi ? ps.goldUpdatedAt : null), now, manual: ps.manualFx)}',
                    subtitleLtr: !Terms.saudi,
                    trailing: PillButton(_refreshing ? '…' : tr('تحديث الآن'), size: BtnSize.xs, onPressed: _refreshing ? null : _refresh),
                  ),
                  ToggleRow(
                    key: const ValueKey('prAuto'),
                    title: tr('تحديث تلقائي'),
                    subtitle: tx('كل ما تفتح التطبيق', 'عند كل فتح للتطبيق'),
                    value: prefs.autoRefresh,
                    onChanged: (v) {
                      save(prefs.copyWith(autoRefresh: v));
                      showToast(context, v ? tx('التحديث التلقائي مفعّل', 'التحديث التلقائي مفعّل') : tx('التحديث التلقائي متوقف', 'التحديث التلقائي متوقف'));
                    },
                  ),
                ],
              ),
              // The authority chosen but its lira grams are not in: the backup shows.
              if (pma && prefs.goldSource == GoldSourcePref.pma && k21 != null && k21.sypSell == null)
                ShopCard(child: Text(tr('تعذّرت قراءة {0} — الذهب الآن من الليرة اليوم (الدولار × الصرف).', [pmaName]), key: const ValueKey('prPmaFallback'), style: TextStyle(color: c.label, fontSize: 13, height: 1.6))),
              if (ps.formatChanged)
                ShopCard(child: Text(PricesState.formatChangedMessage, key: const ValueKey('formatChanged'), style: TextStyle(color: c.danger, fontSize: 13))),
              if (ps.fallbackNotice != null)
                ShopCard(child: Text(ps.fallbackNotice!, key: const ValueKey('fxFallbackPage'), style: TextStyle(color: c.label, fontSize: 13))),
              _HowGroup(open: _howOpen, pma: pma, goldSource: prefs.goldSource, onToggle: () => setState(() => _howOpen = !_howOpen)),
              ],
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardTitle(tx('سعر البيع الجديد يُملأ من', 'سعر البيع الجديد يُعبّأ من')),
                    if (k21 != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(tx('سعر الغرام ${LocalCur.nameAr}: ${auto ? 'من الليرة اليوم ' : ''}(عيار 21: ${LocalCur.n2(k21.usdBuy)} / ${LocalCur.n2(k21.usdSell)} ${LocalCur.sym})', tr('سعر الجرام {0}: (عيار 21: {1} / {2} {3})', [LocalCur.nameAr, LocalCur.n2(k21.usdBuy), LocalCur.n2(k21.usdSell), LocalCur.sym])), style: TextStyle(fontSize: 13, color: c.label)),
                      ),
                    Seg<Side>(
                      key: const ValueKey('prPick'),
                      small: true,
                      options: [(Side.sell, tx('سعر المبيع', 'سعر البيع')), (Side.buy, tr('سعر الشراء'))],
                      value: prefs.pricePick,
                      onChanged: (v) => save(prefs.copyWith(pricePick: v)),
                    ),
                  ],
                ),
              ),
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardTitle(tx('تحويل دفعات الليرة على سعر', 'تحويل دفعات الريال على سعر')),
                    Seg<Side>(
                      key: const ValueKey('prConv'),
                      small: true,
                      options: [(Side.sell, tx('دولار المبيع (افتراضي)', 'سعر بيع الدولار (افتراضي)')), (Side.buy, tx('دولار الشراء', 'سعر شراء الدولار'))],
                      value: prefs.convSide,
                      onChanged: (v) => save(prefs.copyWith(convSide: v)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(Terms.saudi ? tr('1 \$ = {0} ر.س (سعر الربط الرسمي)', [prefs.currencyRate(DisplayCurrency.sar)]) : tr('اليوم: 1 \$ = {0}', [liraText(rate, prefs.liraMode)]), key: const ValueKey('convToday'), style: TextStyle(fontSize: 13, color: c.label)),
                    ),
                  ],
                ),
              ),
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardTitle(tr('عملة الواجهة')),
                    DropdownButtonFormField<DisplayCurrency>(
                      key: const ValueKey('prDisplayCurrency'),
                      initialValue: prefs.displayCurrency,
                      decoration: InputDecoration(labelText: tr('المبالغ تظهر بـ'), floatingLabelBehavior: FloatingLabelBehavior.always),
                      items: [for (final d in shownCurrencies) DropdownMenuItem(value: d, child: Text('${d.labelAr} (${d.code})'))],
                      onChanged: (v) => v == null ? null : save(prefs.withDisplayCurrency(v)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_rateNote(prefs), key: const ValueKey('currencyNote'), style: TextStyle(fontSize: 13, color: c.label)),
                    ),
                    if (prefs.displayCurrency == DisplayCurrency.kwd)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: LabeledField(
                          label: tr('سعر الدولار بالدينار الكويتي'),
                          hint: '${prefs.currencyRate(DisplayCurrency.kwd)}',
                          numeric: true,
                          fieldKey: const ValueKey('kwdRate'),
                          onChanged: (t) {
                            final v = parseNum(t);
                            if (v > 0) save(prefs.withCurrencyRate(DisplayCurrency.kwd, v));
                          },
                        ),
                      ),
                  ],
                ),
              ),
              // Saudi base in the Syrian pound: the small «≈ \$» line under
              // each lira gram price on «أسعار اليوم» (owner, 2026-12-28).
              if (HomeShop.saudi && prefs.displayCurrency == DisplayCurrency.syp)
                ListCard(
                  children: [
                    ToggleRow(
                      key: const ValueKey('prUsdHint'),
                      title: tr('إظهار السعر التقريبي بالدولار'),
                      subtitle: tr('سطر «≈ \$» الصغير تحت سعر الغرام بالليرة'),
                      value: prefs.showUsdHint,
                      onChanged: (v) => save(prefs.withUsdHint(v)),
                    ),
                  ],
                ),
              if (screenThemes.isNotEmpty)
                ShopCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CardTitle(tr('ثيم شاشة الأسعار (داخل المتجر)')),
                      Seg<String>(
                        key: const ValueKey('prScreenTheme'),
                        small: true,
                        options: screenThemes,
                        value: prefs.screenTheme ?? screenThemes.first.$1,
                        onChanged: (v) => save(prefs.withScreenTheme(v)),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(tr('سوف يتم تعديل الشاشة تلقائياً في غضون دقيقة واحدة'), style: TextStyle(fontSize: 13, color: c.label)),
                      ),
                    ],
                  ),
                ),
              if (HomeShop.saudi && ref.watch(currentRoleProvider) == Role.owner && ref.watch(featureOpenProvider(Features.priceScreen)))
                ListCard(
                  children: [
                    ListRow(
                      key: const ValueKey('prBoard'),
                      leading: const IconBox(Icons.connected_tv_rounded, gold: true),
                      title: tr('شاشة الأسعار'),
                      subtitle: tr('أسعار الذهب على شاشة المحل'),
                      trailing: PillButton(tr('فتح'), size: BtnSize.xs, kind: BtnKind.ghost, onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PriceBoardPage()))),
                    ),
                  ],
                ),
              if (auto) PillButton(tr('تعديل يدوي'), kind: BtnKind.ghost, block: true, onPressed: () => _editManually(context, ref, ps)),
              if (auto && (ps.manualGold || ps.manualFx)) ...[
                const SizedBox(height: 10),
                PillButton(tx('رجوع للأسعار المسحوبة', 'العودة إلى الأسعار التلقائية'), kind: BtnKind.ghost, block: true, onPressed: () async {
                  try {
                    await ref.read(pricesServiceProvider).clearManual();
                  } on DataException catch (e) {
                    if (context.mounted) showToast(context, e.messageAr);
                  }
                }),
              ],
              if (alertsOn) ...[
                const SizedBox(height: 16),
                _PriceAlertsCard(
                  key: const ValueKey('priceAlerts'),
                  saved: prefs.priceAlerts,
                  current: {for (final k in karats) k: ?ps.usdPerGram(k, Side.sell)},
                  onSave: (a) async {
                    final latest = ref.read(shopSettingsProvider).value ?? prefs;
                    try {
                      await ref.read(settingsRepoProvider).save(latest.withPriceAlerts(a));
                      if (context.mounted) showToast(context, tr('تم حفظ التنبيهات ✓'));
                    } on DataException catch (e) {
                      if (context.mounted) showToast(context, e.messageAr);
                    }
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// «كيف يقرأ التطبيق الأسعار؟» of the Saudi copy.
List<TextSpan> _howSaudi(TextStyle b) => [
  TextSpan(text: tr('الذهب'), style: b),
  TextSpan(text: tr(': يقرأ التطبيق سعر الجرام لكل عيار (24، 22، 21، 18، 14) شراءً وبيعاً، وهو السعر المعتمد في الحساب.\n')),
  TextSpan(text: tr('سعر الصرف'), style: b),
  TextSpan(text: tr(': تُعرض المبالغ بالريال السعودي حسب سعر الربط الرسمي (1 دولار = 3.75 ريال).\n')),
  TextSpan(text: tr('إذا تعذّرت قراءة الأسعار، يُبقي التطبيق على آخر سعر محفوظ ويعرض تنبيهاً، ويمكنك إدخال السعر يدوياً.')),
];

/// «كيف يقرأ التطبيق الأسعار» of a Syrian shop on the Saudi base: what the
/// app does today (owner 2026-12-30), by the gold source picked.
List<TextSpan> _howPma(TextStyle b, GoldSourcePref g) => [
  TextSpan(text: tr('التحديث'), style: b),
  TextSpan(text: tr(': يجلب الخادم الأسعار كل خمس دقائق، ويجلبها التطبيق أيضاً كل خمس دقائق ما دام مفتوحاً، أو فوراً عند الضغط على «تحديث الآن».\n')),
  TextSpan(text: tr('الذهب'), style: b),
  if (g == GoldSourcePref.pma)
    TextSpan(text: tr(': سعر الغرام بالليرة لعيارات 24 و21 و18 من الهيئة العامة لإدارة المعادن الثمينة (المصدر المختار). عيارا 22 و14، اللذان لا تنشرهما الهيئة، بالليرة = سعر الغرام بالدولار من الليرة اليوم × سعر الصرف. إذا تعذّرت قراءة الهيئة، يبقى آخر سعر رسمي حتى 36 ساعة، ثم ينتقل التطبيق تلقائياً إلى الاحتياطي (الليرة اليوم) ويعرض ملاحظة.\n'))
  else
    TextSpan(text: tr(': سعر الغرام بالدولار (شراء ومبيع) من الليرة اليوم (المصدر المختار)، وبالليرة = الدولار × سعر الصرف لكل العيارات. أسعار الهيئة العامة لإدارة المعادن الثمينة احتياطية.\n')),
  TextSpan(text: tr('الصرف'), style: b),
  TextSpan(text: tr(': من الليرة اليوم وحدها (سعر المبيع افتراضياً)؛ لا يقرأ التطبيق سعر صرف من الهيئة. وبالسعر نفسه تُحوَّل دفعات الليرة إلى دولار.\n')),
  TextSpan(text: tr('عند التعذّر'), style: b),
  TextSpan(text: tr(': إذا لم يُقرأ أي مصدر، يبقى آخر سعر محفوظ ويظهر تنبيه.\n')),
  TextSpan(text: tr('التعديل اليدوي'), style: b),
  TextSpan(text: tr(': «تعديل يدوي» يثبّت السعر الذي تكتبه بدل المسحوب، حتى تضغط «رجوع للأسعار المسحوبة».')),
];

class _HowGroup extends StatelessWidget {
  const _HowGroup({required this.open, required this.onToggle, this.pma = false, this.goldSource = GoldSourcePref.pma});
  final bool open, pma;
  final GoldSourcePref goldSource;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final style = TextStyle(fontSize: 13, height: 1.9, color: c.text);
    const b = TextStyle(fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: GestureDetector(
              key: const ValueKey('prHowH'),
              onTap: onToggle,
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 50,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: c.card,
                  border: Border.all(color: c.line, width: .5),
                  borderRadius: open ? const BorderRadius.vertical(top: Radius.circular(16)) : BorderRadius.circular(999),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(tx('كيف يقرأ التطبيق الأسعار', 'كيف يقرأ التطبيق الأسعار؟'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.value))),
                    AnimatedRotation(turns: open ? .5 : 0, duration: const Duration(milliseconds: 200), child: Icon(Icons.expand_more, color: c.label)),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            Container(
              key: const ValueKey('prHow'),
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.card,
                border: Border(left: BorderSide(color: c.line, width: .5), right: BorderSide(color: c.line, width: .5), bottom: BorderSide(color: c.line, width: .5)),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
              ),
              child: Text.rich(
                TextSpan(
                  style: style,
                  children: Terms.saudi ? _howSaudi(b) : pma ? _howPma(b, goldSource) : [
                    TextSpan(text: tr('الذهب'), style: b),
                    TextSpan(
                      text:
                          tr(' من موقع الليرة اليوم: صفحة لكل عيار (24، 22، 21، 18، 14)، يأخذ منها سعر الغرام بالدولار (شراء ومبيع) وهو المعتمد في الحساب. قيمة الغرام بالليرة يحسبها التطبيق = الدولار × سعر الصرف من قناة الليرة الآن (المبيع افتراضياً)، وبالسعر نفسه تُحوَّل دفعات الليرة إلى دولار.\n'),
                    ),
                    TextSpan(text: tr('الصرف'), style: b),
                    TextSpan(
                      text:
                          tr(' من قناة «الليرة الآن» على تيليجرام: يقرأ آخر المنشورات من الأحدث إلى الأقدم، ويأخذ أول منشور عنوانه «{0}» ويقرأ منه سطر «الدولار الأمريكي: شراء X | مبيع Y». يتجاهل باقي المنشورات (ذهب، محروقات…).\n', [fxPostTitle]),
                    ),
                    TextSpan(
                      text:
                          tr('إذا تعذّرت قراءة أي مصدر (تغيّر شكل الصفحة أو المنشور) يبقى على آخر سعر محفوظ، ويظهر تحذير «تغيّر شكل المصدر — حدّث التطبيق»، ويمكنك إدخال السعر يدوياً.'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _editManually(BuildContext context, WidgetRef ref, PricesState ps) {
  return showShopSheet<void>(context, (ctx) {
    return _ManualPrices(
      gold: ps.gold,
      fx: ps.fx,
      onSave: (gold, fx) async {
        try {
          await ref.read(pricesServiceProvider).setManual(gold: gold, fx: fx);
          if (ctx.mounted) {
            Navigator.pop(ctx);
            showToast(context, tr('تم الحفظ ✓'));
          }
        } on DataException catch (e) {
          if (ctx.mounted) showToast(ctx, e.messageAr);
        }
      },
    );
  });
}

class _ManualPrices extends StatefulWidget {
  const _ManualPrices({required this.gold, required this.fx, required this.onSave});
  final Map<int, KaratPrice> gold;
  final FxRate? fx;
  final Future<void> Function(Map<int, KaratPrice>, FxRate?) onSave;

  @override
  State<_ManualPrices> createState() => _ManualPricesState();
}

class _ManualPricesState extends State<_ManualPrices> {
  final _ctl = <String, TextEditingController>{};
  String? _error;

  TextEditingController _c(String k, double v) => _ctl.putIfAbsent(k, () => TextEditingController(text: v == 0 ? '' : (LocalCur.on && !k.startsWith('u') ? LocalCur.input(v) : v.toString())));

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Saudi shops have no lira rate to type: the riyal is pegged.
  bool get _noLira => LocalCur.saudi;

  void _save() {
    final byKarat = <int, KaratPrice>{};
    var bad = false;
    for (final k in karats) {
      final b = LocalCur.parse(_ctl['b$k']?.text ?? ''), s = LocalCur.parse(_ctl['s$k']?.text ?? '');
      if (!(b > 0 && s > 0)) bad = true;
      byKarat[k] = KaratPrice(usdBuy: b, usdSell: s);
    }
    final ub = parseNum(_ctl['ub']?.text ?? ''), us = parseNum(_ctl['us']?.text ?? '');
    if (!_noLira && !(ub > 0 && us > 0)) bad = true;
    if (bad) {
      setState(() => _error = tx('تأكد من أن جميع الأسعار أرقام أكبر من صفر', 'تأكد من أن جميع الأسعار أرقام أكبر من صفر'));
      return;
    }
    widget.onSave(byKarat, _noLira ? null : FxRate(buy: ub, sell: us));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('تعديل الأسعار يدوياً')),
        for (final k in karats) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 6), child: Text(tr('عيار {0}', [k]), style: TextStyle(fontWeight: FontWeight.w700, color: c.value))),
          Row(
            children: [
              Expanded(child: LabeledField(label: tr('شراء {0}', [LocalCur.sym]), numeric: true, controller: _c('b$k', widget.gold[k]?.usdBuy ?? 0), fieldKey: ValueKey('ep${k}b'))),
              const SizedBox(width: 10),
              Expanded(child: LabeledField(label: tx('مبيع ${LocalCur.sym}', tr('بيع {0}', [LocalCur.sym])), numeric: true, controller: _c('s$k', widget.gold[k]?.usdSell ?? 0), fieldKey: ValueKey('ep${k}s'))),
            ],
          ),
        ],
        if (!_noLira) ...[
        Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 6), child: Text(tr('الدولار (ل.س جديدة)'), style: TextStyle(fontWeight: FontWeight.w700, color: c.value))),
        Row(
          children: [
            Expanded(child: LabeledField(label: tr('شراء'), numeric: true, controller: _c('ub', widget.fx?.buy ?? 0), fieldKey: const ValueKey('epub'))),
            const SizedBox(width: 10),
            Expanded(child: LabeledField(label: tx('مبيع', 'بيع'), numeric: true, controller: _c('us', widget.fx?.sell ?? 0), fieldKey: const ValueKey('epus'))),
          ],
        ),
        ],
        ErrorLine(_error),
        Row(
          children: [
            Expanded(child: PillButton(tr('حفظ'), onPressed: _save)),
            const SizedBox(width: 10),
            Expanded(child: PillButton(tr('إلغاء'), kind: BtnKind.ghost, onPressed: () => Navigator.pop(context))),
          ],
        ),
      ],
    );
  }
}

/// «تنبيه حركة السعر»: an optional upper and lower limit (USD per gram, the
/// sell price) for each karat. Crossing one shows a strip on the home screen.
class _PriceAlertsCard extends StatefulWidget {
  const _PriceAlertsCard({super.key, required this.saved, required this.current, required this.onSave});
  final Map<int, PriceAlert> saved;
  final Map<int, double> current;
  final Future<void> Function(Map<int, PriceAlert>) onSave;

  @override
  State<_PriceAlertsCard> createState() => _PriceAlertsCardState();
}

class _PriceAlertsCardState extends State<_PriceAlertsCard> {
  final _ctl = <String, TextEditingController>{};
  String? _error;
  bool _saving = false;

  TextEditingController _c(String k, double? v) => _ctl.putIfAbsent(k, () => TextEditingController(text: v == null ? '' : (LocalCur.on ? LocalCur.input(v) : _num(v))));

  static String _num(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final out = <int, PriceAlert>{};
    double? read(String key) {
      final t = _ctl[key]?.text.trim() ?? '';
      if (t.isEmpty) return null;
      final v = LocalCur.parse(t);
      return v > 0 ? v : double.nan;
    }

    for (final k in karats) {
      final up = read('u$k'), down = read('d$k');
      if ((up?.isNaN ?? false) || (down?.isNaN ?? false)) {
        setState(() => _error = tx('يجب أن تكون الحدود أرقاماً أكبر من صفر', 'يجب أن تكون الحدود أرقاماً أكبر من صفر'));
        return;
      }
      if (up != null && down != null && down >= up) {
        setState(() => _error = tx('عيار $k: يجب أن يكون حد الانخفاض أقل من حد الارتفاع', tr('عيار {0}: يجب أن يكون الحد الأدنى أقل من الحد الأعلى', [k])));
        return;
      }
      final a = PriceAlert(above: up, below: down);
      if (!a.isEmpty) out[k] = a;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    await widget.onSave(out);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return ShopCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitle(tr('تنبيه حركة السعر')),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(tx('يظهر التنبيه في الواجهة أثناء فتح التطبيق', 'يظهر التنبيه في الواجهة أثناء فتح التطبيق'), style: TextStyle(fontSize: 12, color: c.label, height: 1.6)),
          ),
          for (final k in karats) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
              child: Text(
                widget.current[k] == null ? tr('عيار {0}', [k]) : tr('عيار {0} · الآن \u2066{1}\u2069 {2}', [k, LocalCur.n2(widget.current[k]), LocalCur.sym]),
                style: TextStyle(fontWeight: FontWeight.w700, color: c.value),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: LabeledField(label: tx('نبهني إذا طلع فوق ${LocalCur.sym}', tr('التنبيه عند تجاوز {0}', [LocalCur.sym])), numeric: true, controller: _c('u$k', widget.saved[k]?.above), fieldKey: ValueKey('pa${k}u')),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LabeledField(label: tx('نبهني إذا نزل تحت ${LocalCur.sym}', tr('التنبيه عند الانخفاض عن {0}', [LocalCur.sym])), numeric: true, controller: _c('d$k', widget.saved[k]?.below), fieldKey: ValueKey('pa${k}d')),
                ),
              ],
            ),
          ],
          ErrorLine(_error),
          PillButton(_saving ? '…' : tr('حفظ التنبيهات'), key: const ValueKey('paSave'), block: true, onPressed: _saving ? null : _save),
        ],
      ),
    );
  }
}

/// One line under «عملة الواجهة»: what the rate is and that the calc is unchanged.
String _rateNote(ShopSettings p) {
  final d = p.displayCurrency;
  final tail = LocalCur.showcase ? '' : tx(' · للعرض فقط، ويبقى الحساب والحفظ بالدولار', ' · للعرض فقط، ويبقى الحساب والحفظ بالدولار');
  return switch (d) {
    DisplayCurrency.usd => tx('الواجهة بالدولار كما هي الآن', 'الواجهة بالدولار الأمريكي'),
    DisplayCurrency.syp => tx('بسعر صرف الدولار اليوم بالتطبيق$tail', tr('حسب سعر صرف الدولار اليوم في التطبيق{0}', [tail])),
    _ => '1 \$ = ${p.currencyRate(d)} ${d.symbol} ${d.pegged ? tr('(سعر الربط الرسمي)') : tr('(سعر تقريبي، قابل للتعديل)')}$tail',
  };
}
