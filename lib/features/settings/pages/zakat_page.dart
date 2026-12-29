import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/zakat_logic.dart';
import '../widgets/kit.dart';

/// حاسبة زكاة الذهب: أوزان كل عيار ← الصافي، النصاب، والزكاة بالغرام والقيمة.
/// حساب فقط، ما بتنحفظ أي قيمة ولا بتلمس الحسبة أو المخزون.
class ZakatPage extends ConsumerStatefulWidget {
  const ZakatPage({super.key});

  @override
  ConsumerState<ZakatPage> createState() => _ZakatPageState();
}

class _ZakatPageState extends ConsumerState<ZakatPage> {
  final _nisab = TextEditingController(text: '${zakatNisabPureGrams.toInt()}');
  final _ctls = {for (final k in zakatKarats) k: TextEditingController()};
  late String _since = ref.read(todayProvider);
  Side _side = Side.buy;
  late ZakatCurrency _cur = () {
    final p = ref.read(shopSettingsProvider).value ?? const ShopSettings();
    final d = p.displayCurrency;
    final z = zakatCurrencies.firstWhere((z) => z.code == d.code);
    return z.perUsd == null ? z : ZakatCurrency(z.code, z.name, z.symbol, p.currencyRate(d), approx: z.approx);
  }();

  @override
  void dispose() {
    _nisab.dispose();
    for (final c in _ctls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final ps = ref.watch(pricesStateProvider).value ?? const PricesState();
    final usd24 = ps.usdPerGram(24, _side);
    final syp24 = ps.sypPerGram(24, _side);
    final grams = {for (final k in zakatKarats) k: parseNum(_ctls[k]!.text)};
    final n = parseNum(_nisab.text);
    final nisab = n.isFinite && n > 0 ? n : zakatNisabPureGrams;
    final r = computeZakat(grams, usdPerPureGram: usd24, nisab: nisab);
    final sypRate = (usd24 != null && syp24 != null && usd24 > 0) ? syp24 / usd24 : null;
    final hasInput = r.pureGrams > 0;
    final today = DateTime.parse(ref.watch(todayProvider));
    final daysLeft = zakatDaysLeft(DateTime.parse(_since), today);
    final due = zakatDueDate(DateTime.parse(_since));
    final dueText = '${due.year}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}';
    String money(double usd) {
      if (_cur.code == 'SYP') return sypRate == null ? '—' : liraText(usd * sypRate, LiraMode.newLira);
      if (_cur.code == 'USD') return '${f2(usd)} \$';
      return '${f2(usd * _cur.perUsd!)} ${_cur.symbol}';
    }

    return SubPage(
      title: tr('حاسبة زكاة الذهب'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('الذهب المملوك')),
                for (final k in zakatKarats)
                  LabeledField(
                    label: tx('الوزن بالغرام · عيار $k', tr('الوزن بالجرام · عيار {0}', [k])),
                    controller: _ctls[k],
                    numeric: true,
                    hint: '0',
                    fieldKey: ValueKey('zakat_$k'),
                    onChanged: (_) => setState(() {}),
                  ),
                LabeledField(label: tx('الحد الأدنى لوجوب الزكاة (غرام عيار 24)', 'الحد الأدنى لوجوب الزكاة (جرام عيار 24)'), controller: _nisab, numeric: true, fieldKey: const ValueKey('zakat_min'), onChanged: (_) => setState(() {})),
                DateField(label: tr('تاريخ امتلاك الذهب'), value: _since, onChanged: (d) => setState(() => _since = d), last: today),
                Text(tx('تجب الزكاة إذا بلغ مجموع الذهب ${f2(nisab)} غراماً أو أكثر بعد تحويله إلى عيار 24.', tr('تجب الزكاة إذا بلغ مجموع الذهب {0} جراماً أو أكثر بعد تحويله إلى عيار 24.', [f2(nisab)])), style: TextStyle(fontSize: 12, color: c.label)),
                const SizedBox(height: 4),
                Text(tr('وتُدفع بعد مرور سنة هجرية كاملة (354 يوماً) على امتلاكه، بنسبة 2.5% من وزنه.'), style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(tr('النتيجة')),
                DropdownButtonFormField<ZakatCurrency>(
                  key: const ValueKey('zakat_currency'),
                  isExpanded: true, // a long currency name never runs off a phone (412 wide)
                  initialValue: zakatCurrencies.firstWhere((z) => z.code == _cur.code),
                  decoration: InputDecoration(labelText: tr('عملة النتيجة'), floatingLabelBehavior: FloatingLabelBehavior.always),
                  items: [for (final z in zakatCurrencies) DropdownMenuItem(value: z, child: Text('${z.name} (${z.code})'))],
                  onChanged: (v) => setState(() => _cur = v ?? _cur),
                ),
                if (_cur.perUsd != null && _cur.code != 'USD')
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('1 \$ = ${_cur.perUsd} ${_cur.symbol} ${_cur.approx ? tr('(سعر تقريبي، غير مربوط)') : tr('(سعر الربط الرسمي)')}', style: TextStyle(fontSize: 12, color: c.label)),
                  ),
                const SizedBox(height: 10),
                Seg<Side>(options: [(Side.buy, tr('على سعر الشراء')), (Side.sell, tx('على سعر المبيع', 'على سعر البيع'))], value: _side, onChanged: (v) => setState(() => _side = v)),
                const SizedBox(height: 10),
                KvRow(tr('الوزن محوّلاً إلى عيار 24'), tx('${f2(r.pureGrams)} غ', tr('{0} جم', [f2(r.pureGrams)]))),
                if (r.valueUsd != null) KvRow(tr('القيمة الإجمالية'), money(r.valueUsd!)),
                const SizedBox(height: 8),
                if (!hasInput)
                  Text(tr('أدخل الأوزان لحساب الزكاة'), style: TextStyle(color: c.label))
                else if (!r.reachesNisab)
                  HeroValue(label: tr('لا تجب الزكاة'), value: '0', caption: tx('أقل من ${f2(nisab)} غ عيار 24 · ينقصه ${f2(r.missingForNisab)} غ', tr('أقل من {0} جم عيار 24 · ينقصه {1} جم', [f2(nisab), f2(r.missingForNisab)])))
                else ...[
                  HeroValue(label: tr('وزن الزكاة (عيار 24)'), value: tx('${f2(r.zakatPureGrams)} غ', tr('{0} جم', [f2(r.zakatPureGrams)]))),
                  const SizedBox(height: 8),
                  if (r.zakatUsd != null) KvRow(tr('قيمة الزكاة'), money(r.zakatUsd!), bold: true),
                  KvRow(tr('موعد الزكاة'), dueText),
                  KvRow(tr('المتبقي'), daysLeft > 0 ? tr('{0} يوماً', [daysLeft]) : tr('حان موعدها'), bold: true, valueColor: daysLeft <= 30 ? c.primaryPress : null),
                ],
                if (usd24 == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(tr('تظهر القيمة عند توفر أسعار اليوم'), style: TextStyle(fontSize: 12, color: c.label)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(tx('القيمة محسوبة على سعر ${_side == Side.buy ? 'شراء' : 'مبيع'} غرام عيار 24 اليوم: ${money(usd24)}', tr('القيمة محسوبة على سعر {0} جرام عيار 24 اليوم: {1}', [_side == Side.buy ? tr('شراء') : tr('بيع'), money(usd24)])), style: TextStyle(fontSize: 12, color: c.label)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
