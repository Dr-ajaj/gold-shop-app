/// «الورشة» tab (REFERENCE §26): three segments «الورشات · التفصيل ·
/// التصليح», each gated by its own tool key. A closed segment keeps its
/// place with a small lock; tapping it shows its real look, faded. With none
/// opened the tab shows the workshop's faded look only (decision 2026-12-15).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'orders_view.dart';
import 'workshops_view.dart';
import 'package:material_ui/material_ui.dart';

enum _Seg { workshops, custom, repairs }

const _segKeys = {_Seg.workshops: Features.workshop, _Seg.custom: Features.customOrders, _Seg.repairs: Features.repairs};

class WorkshopScreen extends ConsumerStatefulWidget {
  const WorkshopScreen({super.key});
  @override
  ConsumerState<WorkshopScreen> createState() => _WorkshopScreenState();
}

class _WorkshopScreenState extends ConsumerState<WorkshopScreen> {
  /// Chosen segment (null = the first open one).
  _Seg? _seg;

  /// A locked segment was tapped: show its faded look.
  _Seg? _lockedTap;

  @override
  Widget build(BuildContext context) {
    final open = {for (final s in _Seg.values) s: ref.watch(featureOpenProvider(_segKeys[s]!))};
    final desktop = isDesktopLayout(context);
    final anyOpen = open.values.any((v) => v);
    final seg = _seg != null && open[_seg]! ? _seg! : _Seg.values.firstWhere((s) => open[s]!, orElse: () => _Seg.workshops);
    final shown = _lockedTap ?? seg;
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: desktop ? const EdgeInsets.fromLTRB(24, 22, 24, 24) : const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('الورشة', style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 12),
                // Nothing opened for the shop: the workshop's faded look, as before.
                if (!anyOpen) ...[
                  const LockedToolNote('الورشة مقفولة لهالمحل. هاد شكلها بس، والأرقام أمثلة.'),
                  const LockedLook(message: 'الورشة مقفولة لهالمحل', child: WorkshopLook()),
                ] else ...[
                  SegControl<_Seg>(
                    semanticsLabel: 'أقسام الورشة',
                    options: const [(_Seg.workshops, 'الورشات'), (_Seg.custom, 'التفصيل'), (_Seg.repairs, 'التصليح')],
                    selected: _lockedTap ?? seg,
                    locked: {for (final s in _Seg.values) if (!open[s]!) s},
                    onLockedTap: (s) => setState(() => _lockedTap = s),
                    onChanged: (s) => setState(() {
                      _seg = s;
                      _lockedTap = null;
                    }),
                  ),
                  if (_lockedTap != null) ..._locked(_lockedTap!) else
                    switch (shown) {
                      _Seg.workshops => const WorkshopsView(),
                      _Seg.custom => const OrdersView(key: ValueKey('customOrders'), kind: OrderKind.custom),
                      _Seg.repairs => const OrdersView(key: ValueKey('repairs'), kind: OrderKind.repair),
                    },
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _locked(_Seg s) => switch (s) {
    _Seg.workshops => const [
      LockedToolNote('الورشات مقفولة لهالمحل. هاد شكلها بس، والأرقام أمثلة.'),
      LockedLook(message: 'الورشات مقفولة لهالمحل', child: WorkshopLook()),
    ],
    _Seg.custom => const [
      LockedToolNote('التفصيل مقفول لهالمحل. هاد شكلو بس، والأرقام أمثلة.'),
      LockedLook(message: 'التفصيل مقفول لهالمحل', child: OrdersLook(kind: OrderKind.custom)),
    ],
    _Seg.repairs => const [
      LockedToolNote('التصليح مقفول لهالمحل. هاد شكلو بس، والأرقام أمثلة.'),
      LockedLook(message: 'التصليح مقفول لهالمحل', child: OrdersLook(kind: OrderKind.repair)),
    ],
  };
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
          StatTile(label: 'أجور مستحقة ${DispCur.sym}', value: DispCur.amt(wage)),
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
                Kv('أجور عليك ${DispCur.sym}', DispCur.amt(w.wage)),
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
            SegControl<int>(small: true, options: const [(0, 'تسليم دهب'), (1, 'استلام شغل'), (2, 'دفع أجور')], selected: 1, onChanged: (_) {}),
            TwoCols(
              Field(label: 'الورشة', child: SelectBox<int>(value: 0, items: const [(0, 'ورشة النور'), (1, 'ورشة الأمانة')], onChanged: (_) {})),
              Field(label: 'العيار', child: SelectBox<int>(value: 21, numeric: true, items: const [(18, '18'), (21, '21'), (24, '24')], onChanged: (_) {})),
            ),
            const TwoCols(
              Field(label: 'الوزن المستلم (غ)', child: ReadOnlyBox('20.40')),
              Field(label: 'الذهب المكسور (غ)', child: ReadOnlyBox('0.35')),
            ),
            const Field(label: r'أجرة الورشة $', child: ReadOnlyBox('30')),
            ResultBox(child: HeroBox(label: 'بيضل عند الورشة بعد هالحركة (غ)', child: NetText(21.60, text: f4(21.60)))),
            const SizedBox(height: 12),
            TwoCols(PillButton(label: 'حفظ', onPressed: () {}), PillButton(label: 'إلغاء', kind: BtnKind.ghost, onPressed: () {})),
          ],
        ),
      );
}
