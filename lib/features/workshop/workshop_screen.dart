/// «الورشة» tab (REFERENCE §26). The tool itself comes in step 3. Until the
/// developer opens it for the shop (and it is released) the tab shows the
/// tool's real look with example numbers, faded, and nothing can be used
/// (decision 2026-12-15).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'package:material_ui/material_ui.dart';

class WorkshopScreen extends ConsumerWidget {
  const WorkshopScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(featureOpenProvider(ToolKeys.workshop));
    if (open) return const Center(child: Text('الورشة جاية بالتحديث الجاي'));
    final desktop = isDesktopLayout(context);
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: desktop ? const EdgeInsets.fromLTRB(24, 22, 24, 24) : const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('الورشة', style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 12),
                const LockedToolNote('الورشة مقفولة لهالمحل. هاد شكلها بس، والأرقام أمثلة.'),
                const LockedLook(message: 'الورشة مقفولة لهالمحل', child: WorkshopLook()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Ws {
  const _Ws(this.name, this.number, this.phone, this.gold, this.wage, this.last);
  final String name;
  final String? number, phone;
  final double gold, wage;
  final String last;
}

const _examples = [
  _Ws('ورشة النور', '17', '0933 000 111', 42.35, 61.50, 'استلام شغل · 2026-11-04'),
  _Ws('ورشة الأمانة', '08', null, 12.10, 18.00, 'تسليم دهب · 2026-11-02'),
  _Ws('معلم سامر', null, '0944 000 222', 0, 0, 'كشف مسكّر · 2026-10-28'),
];

/// The workshop tool's look with example numbers (approved preview 2026-12-14):
/// totals, «+ حركة / + ورشة», the workshops, and a «حركة ورشة» form.
class WorkshopLook extends StatelessWidget {
  const WorkshopLook({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final gold = _examples.fold(0.0, (a, w) => a + w.gold), wage = _examples.fold(0.0, (a, w) => a + w.wage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(tiles: [
          StatTile(label: 'دهب عند الورشات (غ)', value: f4(gold)),
          StatTile(label: r'أجور مستحقة $', value: f2(wage)),
        ]),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TwoCols(
            PillButton(label: '+ حركة', onPressed: () {}),
            PillButton(label: '+ ورشة', kind: BtnKind.ghost, onPressed: () {}),
          ),
        ),
        for (final w in _examples)
          Container(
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
                Row(children: [
                  Expanded(child: Text(w.name, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
                  if (w.number != null) Badge2('رقم الورشة ${w.number}'),
                ]),
                if (w.phone != null) Kv('موبايل', w.phone!),
                Kv('دهب عندها (غ)', f4(w.gold)),
                Kv(r'أجور عليك $', f2(w.wage)),
                Padding(padding: const EdgeInsets.only(top: 4), child: SmallText(w.last, size: 12)),
              ],
            ),
          ),
        const SizedBox(height: 6),
        const _MoveLook(),
      ],
    );
  }
}

class _MoveLook extends StatelessWidget {
  const _MoveLook();
  @override
  Widget build(BuildContext context) => GCard(
        title: 'حركة ورشة',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegControl<int>(small: true, options: const [(0, 'تسليم دهب'), (1, 'استلام شغل')], selected: 1, onChanged: (_) {}),
            TwoCols(
              Field(label: 'الورشة', child: SelectBox<int>(value: 0, items: const [(0, 'ورشة النور'), (1, 'ورشة الأمانة')], onChanged: (_) {})),
              Field(label: 'العيار', child: SelectBox<int>(value: 21, numeric: true, items: const [(18, '18'), (21, '21'), (24, '24')], onChanged: (_) {})),
            ),
            const TwoCols(
              Field(label: 'الوزن المستلم (غ)', child: ReadOnlyBox('20.40')),
              Field(label: 'الهالك (غ)', child: ReadOnlyBox('0.35')),
            ),
            const Field(label: r'أجرة الورشة $', child: ReadOnlyBox('30')),
            ResultBox(child: HeroBox(label: 'بيضل عند الورشة بعد هالحركة (غ)', child: NetText(21.60, text: f4(21.60)))),
            const SizedBox(height: 12),
            TwoCols(PillButton(label: 'حفظ', onPressed: () {}), PillButton(label: 'إلغاء', kind: BtnKind.ghost, onPressed: () {})),
          ],
        ),
      );
}
