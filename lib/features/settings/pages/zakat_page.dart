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
  final _ctls = {for (final k in zakatKarats) k: TextEditingController()};

  @override
  void dispose() {
    for (final c in _ctls.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final ps = ref.watch(pricesStateProvider).value ?? const PricesState();
    final usd24 = ps.usdPerGram(24, Side.buy);
    final syp24 = ps.sypPerGram(24, Side.buy);
    final grams = {for (final k in zakatKarats) k: parseNum(_ctls[k]!.text)};
    final r = computeZakat(grams, usdPerPureGram: usd24);
    final sypRate = (usd24 != null && syp24 != null && usd24 > 0) ? syp24 / usd24 : null;
    final hasInput = r.pureGrams > 0;

    return SubPage(
      title: 'حاسبة زكاة الذهب',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardTitle('أوزان الذهب المملوك'),
                for (final k in zakatKarats)
                  LabeledField(
                    label: 'عيار $k (غرام)',
                    controller: _ctls[k],
                    numeric: true,
                    hint: '0',
                    fieldKey: ValueKey('zakat_$k'),
                    onChanged: (_) => setState(() {}),
                  ),
                Text('النصاب ${zakatNisabPureGrams.toInt()} غ ذهب صافي (عيار 24)، والزكاة 2.5% بعد مرور سنة هجرية كاملة.', style: TextStyle(fontSize: 12, color: c.label)),
              ],
            ),
          ),
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardTitle('النتيجة'),
                KvRow('الصافي (عيار 24)', '${f2(r.pureGrams)} غ'),
                if (r.valueUsd != null) KvRow('القيمة الكلية', '${f2(r.valueUsd!)} \$'),
                const SizedBox(height: 8),
                if (!hasInput)
                  Text('أدخل الأوزان لتظهر الزكاة', style: TextStyle(color: c.label))
                else if (!r.reachesNisab)
                  HeroValue(label: 'لا زكاة', value: '0', caption: 'لم يبلغ النصاب · ينقصه ${f2(r.missingForNisab)} غ صافي')
                else ...[
                  HeroValue(label: 'الزكاة الواجبة (ذهب عيار 24)', value: '${f2(r.zakatPureGrams)} غ'),
                  const SizedBox(height: 8),
                  if (r.zakatUsd != null) KvRow('الزكاة بالدولار', '${f2(r.zakatUsd!)} \$', bold: true),
                  if (r.zakatUsd != null && sypRate != null) KvRow('الزكاة بالليرة', liraText(r.zakatUsd! * sypRate, LiraMode.newLira), bold: true),
                ],
                if (usd24 == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('القيمة بتظهر لما تتوفر أسعار اليوم', style: TextStyle(fontSize: 12, color: c.label)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('القيمة على سعر شراء غرام 24 اليوم: ${f2(usd24)} \$', style: TextStyle(fontSize: 12, color: c.label)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
