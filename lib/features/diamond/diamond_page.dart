import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:gold_core/gold_core.dart' show NumMask, Terms, tr;
import 'package:gold_shop_app/data/models/settings.dart' show DisplayCurrency;
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:material_ui/material_ui.dart';

/// [usd] in the shop's currency as a whole number with thousands apart: these
/// are totals of the whole shop, too long to read otherwise.
String wholeMoney(double usd) {
  if (NumMask.on) return NumMask.text;
  final v = LocalCur.value(usd).round();
  return '${v < 0 ? '\u200E-' : ''}${v.abs().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}';
}

String wholeMoneySym(double usd) => '${wholeMoney(usd)} ${LocalCur.sym}';

/// A diamond tool: one column on a phone or an upright tablet, two panes when
/// the phone is held sideways, and two columns of [desktopPageWidth] on a
/// laptop or a tablet held sideways (the desktop layout of the other pages).
class DiamondPage extends StatelessWidget {
  const DiamondPage({super.key, required this.title, required this.start, this.end = const [], this.back});
  final String title;
  final List<Widget> start, end;

  /// Name of the page behind it; null = «الإعدادات».
  final String? back;

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopLayout(context);
    if (end.isEmpty || !(desktop || isPhoneLandscape(context))) {
      return SubPage(
        title: title,
        backLabel: back,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...start, ...end]),
      );
    }
    final c = context.shop;
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: true,
        toolbarHeight: desktop ? 52 : 46,
        shape: Border(bottom: BorderSide(color: c.line, width: .5)),
        leadingWidth: 120,
        leading: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.chevron_left, color: c.primaryPress),
            label: Text(back ?? tr('الإعدادات'), style: TextStyle(color: c.primaryPress, fontWeight: FontWeight.w700)),
          ),
        ),
        title: Text(title, style: const TextStyle(fontSize: 17)),
      ),
      body: SafeArea(
        child: desktop
            ? SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: desktopPageWidth),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final col in [start, end]) ...[
                          if (col == end) const SizedBox(width: 16),
                          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: col)),
                        ],
                      ],
                    ),
                  ),
                ),
              )
            : LandPanes(start: start, end: end),
      ),
    );
  }
}

/// The names he chose (2026-12-26, 2026-12-28); each is written here alone.
String get expertName => tr('القطع الراكدة');
String get opportunityName => tr('تنبيه السعر');
String get wealthName => tr('قيمة ذهبك الآن');
String get shieldName => tr('ذهب التعويض');
String get occasionsName => tr('مناسباتك');
String get seasonsName => tr('مبيعات المواسم');

/// A text with grams in the market's words: «جم» / «جرام» in the Saudi
/// market (the Arabic key, its English kept), «غ» / «غرام» in the Syrian one
/// (Dar Dahab's words, REFERENCE §74).
String gx(String saudi, [List<Object?> args = const []]) =>
    Terms.saudi ? tr(saudi, args) : tr(saudi.replaceAll('جرام', 'غرام').replaceAll(RegExp(r'(?<![\u0600-\u06FF])جم(?![\u0600-\u06FF])'), 'غ'), args);

/// The currency of «قيمة ذهبك الآن»: the one the shop chose (the Syrian pound
/// too, at the app's day rate), dollars when it has no rate.
DisplayCurrency get wealthCurrency => DispCur.cur != DisplayCurrency.usd && DispCur.rate > 0 ? DispCur.cur : DisplayCurrency.usd;

/// [usd] as a whole number in [wealthCurrency], with its symbol.
String wealthMoneySym(double usd) {
  final cur = wealthCurrency;
  if (NumMask.on) return '${NumMask.text} ${cur.symbol}';
  final v = (cur == DisplayCurrency.usd ? usd : usd * DispCur.rate).round();
  final n = '${v < 0 ? '\u200E-' : ''}${v.abs().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},')}';
  return Terms.english ? '${cur.symbol} $n' : '$n ${cur.symbol}';
}

/// «بالليرة السورية» / «بالريال السعودي» …: the currency the value is shown in.
String wealthSub() => switch (wealthCurrency) {
  DisplayCurrency.usd => tr('بالدولار'),
  DisplayCurrency.syp => tr('بالليرة السورية'),
  DisplayCurrency.sar => tr('بالريال السعودي'),
  DisplayCurrency.kwd => tr('بالدينار الكويتي'),
  DisplayCurrency.qar => tr('بالريال القطري'),
  DisplayCurrency.aed => tr('بالدرهم الإماراتي'),
  DisplayCurrency.bhd => tr('بالدينار البحريني'),
  DisplayCurrency.omr => tr('بالريال العماني'),
  DisplayCurrency.jod => tr('بالدينار الأردني'),
};

/// A name, its number and a bar.
class NameBar extends StatelessWidget {
  const NameBar({super.key, required this.name, required this.value, required this.fraction});
  final String name, value;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: TextStyle(fontSize: 14, color: c.value))),
              Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.value)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(value: fraction.clamp(0, 1).toDouble(), minHeight: 6, color: c.primary, backgroundColor: c.soft),
          ),
        ],
      ),
    );
  }
}

/// «عيار 21» with a small line under it, a bar, and its number.
class KaratBar extends StatelessWidget {
  const KaratBar({super.key, required this.karat, required this.sub, required this.value, required this.fraction, this.valueSub, this.color});
  final int karat;
  final String sub, value;
  final String? valueSub;
  final double fraction;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('عيار {0}', [karat]), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.value)),
                    Text(sub, style: TextStyle(fontSize: 12, color: c.label)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color ?? c.value)),
                  if (valueSub != null) Text(valueSub!, style: TextStyle(fontSize: 12, color: c.label)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(value: fraction.clamp(0, 1).toDouble(), minHeight: 6, color: c.primary, backgroundColor: c.soft),
          ),
        ],
      ),
    );
  }
}
