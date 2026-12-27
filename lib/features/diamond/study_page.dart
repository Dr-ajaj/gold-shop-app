import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/numbers.dart' show StatCard, StatGrid;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart' show allExpensesProvider, allSalesProvider;
import 'package:gold_shop_app/features/settings/widgets/kit.dart' hide StatTile;
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart';
import 'study.dart';

/// «دراسة الجدوى»: this shop's break-even, then a branch he thinks of opening.
class StudyPage extends ConsumerStatefulWidget {
  const StudyPage({super.key, this.back});
  final String? back;

  @override
  ConsumerState<StudyPage> createState() => _StudyPageState();
}

class _StudyPageState extends ConsumerState<StudyPage> {
  final _rent = TextEditingController(), _pay = TextEditingController(), _other = TextEditingController(), _setup = TextEditingController(), _grams = TextEditingController();

  @override
  void dispose() {
    for (final x in [_rent, _pay, _other, _setup, _grams]) {
      x.dispose();
    }
    super.dispose();
  }

  double _usd(TextEditingController x) {
    final v = LocalCur.parse(x.text.trim());
    return v.isFinite && v > 0 ? v : 0;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final pace = ShopPace.of(ref.watch(allSalesProvider).value ?? const [], ref.watch(allExpensesProvider).value ?? const [], ref.watch(todayProvider));
    final now = Study(expensesUsd: pace.expensesUsd, profitPerGram: pace.profitPerGram, grams: pace.grams);
    final typed = parseNum(_grams.text.trim());
    final plan = Study(expensesUsd: _usd(_rent) + _usd(_pay) + _usd(_other), profitPerGram: pace.profitPerGram, grams: typed.isFinite && typed > 0 ? typed : pace.grams, setupUsd: _usd(_setup));
    String g(double v) => tr('{0} جم', [NumMask.on ? NumMask.text : f2(v)]);
    Widget small(String t) => Text(t, style: TextStyle(fontSize: 13, color: c.label, height: 1.6));
    Widget field(String label, TextEditingController x, {String? hint, String? key}) =>
        LabeledField(label: label, controller: x, numeric: true, hint: hint ?? '0', fieldKey: key == null ? null : ValueKey(key), onChanged: (_) => setState(() {}));
    final need = now.needGrams, planNeed = plan.needGrams;
    return DiamondPage(
      title: tr('دراسة الجدوى'),
      back: widget.back,
      start: [
        const BranchPicker(),
        if (pace.months == 0 || need == null || pace.expensesUsd <= 0)
          ShopCard(child: Text(tr('سجّل مبيعات ومصروفات شهر كامل لتظهر دراسة محلك.'), textAlign: TextAlign.center, style: TextStyle(color: c.label, height: 1.6)))
        else
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                small(tr('محلك يغطي مصروفاته ببيع')),
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(text: g(need), children: [TextSpan(text: '  ${tr('في الشهر')}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: c.label))]),
                  key: const ValueKey('studyNeed'),
                  style: numberStyle(c, size: 34).copyWith(color: c.value),
                ),
                const SizedBox(height: 10),
                NameBar(name: tr('مبيعاتك الآن'), value: g(pace.grams), fraction: NumMask.on ? 0 : need / (pace.grams > 0 ? pace.grams : need)),
                const SizedBox(height: 8),
                StatGrid(
                  children: [
                    StatCard(label: tr('المصروفات شهرياً {0}', [LocalCur.sym]), value: wholeMoney(pace.expensesUsd)),
                    StatCard(label: tr('ربح الجرام {0}', [LocalCur.sym]), value: LocalCur.n2(pace.profitPerGram)),
                  ],
                ),
                const SizedBox(height: 10),
                KvRow(tr('يبقى لك بعد المصروفات'), wholeMoneySym(now.monthUsd), bold: true, valueColor: now.monthUsd < 0 ? c.danger : null),
                small(tr('متوسط الأشهر الكاملة الأخيرة: {0}', [pace.months])),
              ],
            ),
          ),
      ],
      end: [
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle(tr('أفكر في فتح فرع')),
              Row(
                children: [
                  Expanded(child: field(tr('الإيجار شهرياً {0}', [LocalCur.sym]), _rent, key: 'studyRent')),
                  const SizedBox(width: 12),
                  Expanded(child: field(tr('الرواتب شهرياً {0}', [LocalCur.sym]), _pay, key: 'studyPay')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: field(tr('مصروفات أخرى {0}', [LocalCur.sym]), _other, key: 'studyOther')),
                  const SizedBox(width: 12),
                  Expanded(child: field(tr('تكلفة التجهيز {0}', [LocalCur.sym]), _setup, key: 'studySetup')),
                ],
              ),
              field(tr('المبيعات المتوقعة شهرياً (جم)'), _grams, hint: f2(pace.grams), key: 'studyGrams'),
              if (plan.expensesUsd > 0 && planNeed != null) ...[
                const Divider(height: 24),
                KvRow(tr('يغطي مصروفاته ببيع'), g(planNeed), bold: true),
                KvRow(tr('يبقى بعد المصروفات'), wholeMoneySym(plan.monthUsd), valueColor: plan.monthUsd < 0 ? c.danger : null),
                if (plan.setupUsd > 0) KvRow(tr('استرداد تكلفة التجهيز'), plan.paybackMonths == null ? tr('لا يسترد بهذه المبيعات') : tr('خلال {0} شهراً', [plan.paybackMonths])),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
