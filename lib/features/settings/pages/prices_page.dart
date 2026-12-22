import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/dates.dart';
import '../widgets/kit.dart';

/// `اليوم 10:00` / `2026-11-04 10:00` / `—`, with `· يدوي` for manual prices.
String freshness(DateTime? at, DateTime now, {bool manual = false}) {
  if (at == null) return '—';
  final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
  final t = sameDay ? 'اليوم ${hmOf(at)}' : '${ymdOf(at)} ${hmOf(at)}';
  return manual ? '$t · يدوي' : t;
}

/// The one line of «الأسعار ومصدرها» when the plan has no automatic prices.
String get manualOnlyLine => tx('الأسعار بتنكتبها بإيدك كل يوم. التحديث التلقائي بالنسخة الكاملة.', 'تُدخل الأسعار يدوياً كل يوم. التحديث التلقائي متاح في النسخة الكاملة.');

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
                      PillButton('تعديل يدوي', key: const ValueKey('prManualEdit'), block: true, onPressed: () => _editManually(context, ref, ps)),
                    ],
                  ),
                ),
                ListCard(
                  children: [
                    ListRow(
                      leading: const IconBox(Icons.sell_outlined, gold: true),
                      title: 'الذهب',
                      subtitle: freshness(ps.goldUpdatedAt, now, manual: ps.manualGold),
                    ),
                    ListRow(
                      leading: const IconBox(Icons.payments_outlined, gold: true),
                      title: 'الصرف',
                      subtitle: freshness(ps.fxUpdatedAt, now, manual: ps.manualFx),
                    ),
                  ],
                ),
              ],
              // Automatic prices (the plan's `auto_prices` open): as before.
              if (auto) ...[
              // The Saudi copy does not name where prices come from.
              if (!Terms.saudi)
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CardTitle('مصدر الأسعار'),
                    Seg<PricesSourcePref>(
                      key: const ValueKey('prSource'),
                      options: [for (final p in PricesSourcePref.values) (p, p.labelAr)],
                      value: prefs.pricesSource,
                      onChanged: (v) {
                        if (v == prefs.pricesSource) return;
                        save(prefs.withPricesSource(v)).then((_) => _refresh());
                        showToast(context, 'المصدر: ${v.labelAr}');
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'إذا تعذّر المصدر المختار، التطبيق بيجرّب التاني تلقائياً وبيعرض ملاحظة صغيرة.',
                      style: TextStyle(fontSize: 12, color: c.label, height: 1.6),
                    ),
                  ],
                ),
              ),
              ListCard(
                children: [
                  ListRow(
                    leading: const IconBox(Icons.sell_outlined, gold: true),
                    title: tx('الذهب: الليرة اليوم', 'الذهب'),
                    subtitle: '${tx('sp-today.com · ', '')}${freshness(ps.goldUpdatedAt, now, manual: ps.manualGold)}',
                    subtitleLtr: !Terms.saudi,
                    trailing: Terms.saudi ? null : PillButton('فتح الليرة اليوم', size: BtnSize.xs, kind: BtnKind.ghost, onPressed: () => launchUrl(Uri.parse('https://sp-today.com'), mode: LaunchMode.externalApplication)),
                  ),
                  ListRow(
                    leading: const IconBox(Icons.payments_outlined, gold: true),
                    title: Terms.saudi ? 'سعر الصرف' : prefs.pricesSource == PricesSourcePref.site ? 'الصرف: الليرة اليوم' : 'الصرف: قناة الليرة الآن',
                    subtitle: '${Terms.saudi ? '' : '${prefs.pricesSource == PricesSourcePref.site ? 'sp-today.com' : 't.me/sy2naw'} · '}${freshness(ps.fxUpdatedAt, now, manual: ps.manualFx)}',
                    subtitleLtr: !Terms.saudi,
                    trailing: PillButton(_refreshing ? '…' : 'تحديث الآن', size: BtnSize.xs, onPressed: _refreshing ? null : _refresh),
                  ),
                  ToggleRow(
                    key: const ValueKey('prAuto'),
                    title: 'تحديث تلقائي',
                    subtitle: tx('كل ما تفتح التطبيق', 'عند كل فتح للتطبيق'),
                    value: prefs.autoRefresh,
                    onChanged: (v) {
                      save(prefs.copyWith(autoRefresh: v));
                      showToast(context, v ? tx('التحديث التلقائي شغّال', 'التحديث التلقائي مفعّل') : tx('التحديث التلقائي موقّف', 'التحديث التلقائي متوقف'));
                    },
                  ),
                ],
              ),
              if (ps.formatChanged)
                ShopCard(child: Text(PricesState.formatChangedMessage, key: const ValueKey('formatChanged'), style: TextStyle(color: c.danger, fontSize: 13))),
              if (ps.fallbackNotice != null)
                ShopCard(child: Text(ps.fallbackNotice!, key: const ValueKey('fxFallbackPage'), style: TextStyle(color: c.label, fontSize: 13))),
              _HowGroup(open: _howOpen, onToggle: () => setState(() => _howOpen = !_howOpen)),
              ],
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CardTitle(tx('سعر البيع الجديد بينعبّى من', 'سعر البيع الجديد يُعبّأ من')),
                    if (k21 != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('${tx('سعر الغرام بالدولار', 'سعر الجرام بالدولار')}: ${auto && !Terms.saudi ? 'من الليرة اليوم ' : ''}(عيار 21: ${f2(k21.usdBuy)} / ${f2(k21.usdSell)} \$)', style: TextStyle(fontSize: 13, color: c.label)),
                      ),
                    Seg<Side>(
                      key: const ValueKey('prPick'),
                      small: true,
                      options: [(Side.sell, tx('سعر المبيع', 'سعر البيع')), (Side.buy, 'سعر الشراء')],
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
                      child: Text(Terms.saudi ? '1 \$ = ${prefs.currencyRate(DisplayCurrency.sar)} ر.س (سعر الربط الرسمي)' : 'اليوم: 1 \$ = ${liraText(rate, prefs.liraMode)}', key: const ValueKey('convToday'), style: TextStyle(fontSize: 13, color: c.label)),
                    ),
                  ],
                ),
              ),
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CardTitle('عرض الليرة'),
                    Seg<LiraMode>(
                      key: const ValueKey('prLira'),
                      small: true,
                      options: const [(LiraMode.newLira, 'جديدة'), (LiraMode.oldLira, 'قديمة'), (LiraMode.both, 'الاثنتين')],
                      value: prefs.liraMode,
                      onChanged: (v) => save(prefs.copyWith(liraMode: v)),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('مثال: ${liraText(928.5, prefs.liraMode)}', key: const ValueKey('liraExample'), style: TextStyle(fontSize: 13, color: c.label)),
                    ),
                  ],
                ),
              ),
              ShopCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const CardTitle('عملة الواجهة'),
                    DropdownButtonFormField<DisplayCurrency>(
                      key: const ValueKey('prDisplayCurrency'),
                      initialValue: prefs.displayCurrency,
                      decoration: const InputDecoration(labelText: 'المبالغ تظهر بـ', floatingLabelBehavior: FloatingLabelBehavior.always),
                      items: [for (final d in DisplayCurrency.values) DropdownMenuItem(value: d, child: Text('${d.labelAr} (${d.code})'))],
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
                          label: 'سعر الدولار بالدينار الكويتي',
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
              if (screenThemes.isNotEmpty)
                ShopCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CardTitle('ثيم شاشة الأسعار'),
                      Seg<String>(
                        key: const ValueKey('prScreenTheme'),
                        small: true,
                        options: screenThemes,
                        value: prefs.screenTheme ?? screenThemes.first.$1,
                        onChanged: (v) => save(prefs.withScreenTheme(v)),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('الشاشة بالمحل بتتغيّر لحالها خلال دقيقة', style: TextStyle(fontSize: 13, color: c.label)),
                      ),
                    ],
                  ),
                ),
              if (auto) PillButton('تعديل يدوي', kind: BtnKind.ghost, block: true, onPressed: () => _editManually(context, ref, ps)),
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
                      if (context.mounted) showToast(context, 'تم حفظ التنبيهات ✓');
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
  TextSpan(text: 'الذهب', style: b),
  const TextSpan(text: ': يقرأ التطبيق سعر الجرام لكل عيار (24، 22، 21، 18، 14) شراءً وبيعاً، وهو السعر المعتمد في الحساب.\n'),
  TextSpan(text: 'سعر الصرف', style: b),
  const TextSpan(text: ': تُعرض المبالغ بالريال السعودي حسب سعر الربط الرسمي (1 دولار = 3.75 ريال).\n'),
  const TextSpan(text: 'إذا تعذّرت قراءة الأسعار، يُبقي التطبيق على آخر سعر محفوظ ويعرض تنبيهاً، ويمكنك إدخال السعر يدوياً.'),
];

class _HowGroup extends StatelessWidget {
  const _HowGroup({required this.open, required this.onToggle});
  final bool open;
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
                    Expanded(child: Text(tx('كيف بيقرأ التطبيق الأسعار', 'كيف يقرأ التطبيق الأسعار؟'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: c.value))),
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
                  children: Terms.saudi ? _howSaudi(b) : [
                    const TextSpan(text: 'الذهب', style: b),
                    const TextSpan(
                      text:
                          ' من موقع الليرة اليوم: صفحة لكل عيار (24، 22، 21، 18، 14)، بياخد منها سعر الغرام بالدولار (شراء ومبيع) وهو اللي بيدخل بالحسبة. قيمة الغرام بالليرة بيحسبها التطبيق = الدولار × سعر الصرف من قناة الليرة الآن (المبيع افتراضياً)، ونفس السعر بيحوّل دفعات الليرة لدولار.\n',
                    ),
                    const TextSpan(text: 'الصرف', style: b),
                    const TextSpan(
                      text:
                          ' من قناة «الليرة الآن» على تيليجرام: بيقرأ آخر المنشورات من الأحدث للأقدم، وبياخد أول منشور عنوانو «$fxPostTitle» وبيقرأ منو سطر «الدولار الأمريكي: شراء X | مبيع Y». باقي المنشورات (ذهب، محروقات…) بيتجاهلها.\n',
                    ),
                    const TextSpan(
                      text:
                          'إذا ما قدر يقرأ أي مصدر (تغيّر شكل الصفحة أو المنشور) بيضل على آخر سعر محفوظ، وبيطلع تحذير «تغيّر شكل المصدر — حدّث التطبيق»، وفيك تدخل السعر يدوي.',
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
            showToast(context, 'تم الحفظ ✓');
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
  final Future<void> Function(Map<int, KaratPrice>, FxRate) onSave;

  @override
  State<_ManualPrices> createState() => _ManualPricesState();
}

class _ManualPricesState extends State<_ManualPrices> {
  final _ctl = <String, TextEditingController>{};
  String? _error;

  TextEditingController _c(String k, double v) => _ctl.putIfAbsent(k, () => TextEditingController(text: v == 0 ? '' : v.toString()));

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final byKarat = <int, KaratPrice>{};
    var bad = false;
    for (final k in karats) {
      final b = parseNum(_ctl['b$k']?.text ?? ''), s = parseNum(_ctl['s$k']?.text ?? '');
      if (!(b > 0 && s > 0)) bad = true;
      byKarat[k] = KaratPrice(usdBuy: b, usdSell: s);
    }
    final ub = parseNum(_ctl['ub']?.text ?? ''), us = parseNum(_ctl['us']?.text ?? '');
    if (!(ub > 0 && us > 0)) bad = true;
    if (bad) {
      setState(() => _error = tx('تأكد إنو كل الأسعار أرقام أكبر من صفر', 'تأكد من أن جميع الأسعار أرقام أكبر من صفر'));
      return;
    }
    widget.onSave(byKarat, FxRate(buy: ub, sell: us));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('تعديل الأسعار يدوياً'),
        for (final k in karats) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 6), child: Text('عيار $k', style: TextStyle(fontWeight: FontWeight.w700, color: c.value))),
          Row(
            children: [
              Expanded(child: LabeledField(label: r'شراء $', numeric: true, controller: _c('b$k', widget.gold[k]?.usdBuy ?? 0), fieldKey: ValueKey('ep${k}b'))),
              const SizedBox(width: 10),
              Expanded(child: LabeledField(label: r'مبيع $', numeric: true, controller: _c('s$k', widget.gold[k]?.usdSell ?? 0), fieldKey: ValueKey('ep${k}s'))),
            ],
          ),
        ],
        Padding(padding: const EdgeInsets.fromLTRB(4, 6, 4, 6), child: Text('الدولار (ل.س جديدة)', style: TextStyle(fontWeight: FontWeight.w700, color: c.value))),
        Row(
          children: [
            Expanded(child: LabeledField(label: 'شراء', numeric: true, controller: _c('ub', widget.fx?.buy ?? 0), fieldKey: const ValueKey('epub'))),
            const SizedBox(width: 10),
            Expanded(child: LabeledField(label: tx('مبيع', 'بيع'), numeric: true, controller: _c('us', widget.fx?.sell ?? 0), fieldKey: const ValueKey('epus'))),
          ],
        ),
        ErrorLine(_error),
        Row(
          children: [
            Expanded(child: PillButton('حفظ', onPressed: _save)),
            const SizedBox(width: 10),
            Expanded(child: PillButton('إلغاء', kind: BtnKind.ghost, onPressed: () => Navigator.pop(context))),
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

  TextEditingController _c(String k, double? v) => _ctl.putIfAbsent(k, () => TextEditingController(text: v == null ? '' : _num(v)));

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
      final v = parseNum(t);
      return v > 0 ? v : double.nan;
    }

    for (final k in karats) {
      final up = read('u$k'), down = read('d$k');
      if ((up?.isNaN ?? false) || (down?.isNaN ?? false)) {
        setState(() => _error = tx('الحدود لازم تكون أرقام أكبر من صفر', 'يجب أن تكون الحدود أرقاماً أكبر من صفر'));
        return;
      }
      if (up != null && down != null && down >= up) {
        setState(() => _error = tx('عيار $k: حد النزول لازم يكون أقل من حد الطلوع', 'عيار $k: يجب أن يكون الحد الأدنى أقل من الحد الأعلى'));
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
          const CardTitle('تنبيه حركة السعر'),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(tx('التنبيه بيبين بالواجهة وإنت فاتح التطبيق', 'يظهر التنبيه في الواجهة أثناء فتح التطبيق'), style: TextStyle(fontSize: 12, color: c.label, height: 1.6)),
          ),
          for (final k in karats) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
              child: Text(
                widget.current[k] == null ? 'عيار $k' : 'عيار $k · الآن \u2066${f2(widget.current[k])}\u2069 \$',
                style: TextStyle(fontWeight: FontWeight.w700, color: c.value),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: LabeledField(label: r'نبهني إذا طلع فوق $', numeric: true, controller: _c('u$k', widget.saved[k]?.above), fieldKey: ValueKey('pa${k}u')),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LabeledField(label: r'نبهني إذا نزل تحت $', numeric: true, controller: _c('d$k', widget.saved[k]?.below), fieldKey: ValueKey('pa${k}d')),
                ),
              ],
            ),
          ],
          ErrorLine(_error),
          PillButton(_saving ? '…' : 'حفظ التنبيهات', key: const ValueKey('paSave'), block: true, onPressed: _saving ? null : _save),
        ],
      ),
    );
  }
}

/// One line under «عملة الواجهة»: what the rate is and that the calc is unchanged.
String _rateNote(ShopSettings p) {
  final d = p.displayCurrency;
  final tail = tx(' · عرض فقط، الحسبة والحفظ بالدولار متل ما هي', ' · للعرض فقط، ويبقى الحساب والحفظ بالدولار');
  return switch (d) {
    DisplayCurrency.usd => tx('الواجهة بالدولار متل اليوم', 'الواجهة بالدولار الأمريكي'),
    DisplayCurrency.syp => tx('بسعر صرف الدولار اليوم بالتطبيق$tail', 'حسب سعر صرف الدولار اليوم في التطبيق$tail'),
    _ => '1 \$ = ${p.currencyRate(d)} ${d.symbol} ${d.pegged ? '(سعر الربط الرسمي)' : '(سعر تقريبي، قابل للتعديل)'}$tail',
  };
}
