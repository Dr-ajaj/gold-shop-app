/// «الورشة» tab (REFERENCE §26): three segments «الورشات · التفصيل ·
/// التصليح», each gated by its own tool key. A closed segment keeps its
/// place with a small lock; tapping it shows its real look, faded. With none
/// opened the tab shows the workshop's faded look only (decision 2026-12-15).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/adaptive.dart';
import 'package:gold_shop_app/core/layout/finger_pager.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/data/showcase.dart' show saudiModeProvider;
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:gold_shop_app/features/tools/locked_tool.dart';
import 'orders_view.dart';
import 'workshop_providers.dart';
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

  /// «بحث» (the Saudi base): the field is open / its text.
  bool _searching = false;
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final open = {for (final s in _Seg.values) s: ref.watch(featureOpenProvider(_segKeys[s]!))};
    final desktop = isDesktopLayout(context);
    final anyOpen = open.values.any((v) => v);
    final seg = _seg != null && open[_seg]! ? _seg! : _Seg.values.firstWhere((s) => open[s]!, orElse: () => _Seg.workshops);
    final shown = _lockedTap ?? seg;
    final segs = SegControl<_Seg>(
                    semanticsLabel: tr('أقسام الورشة'),
                    options: [(_Seg.workshops, tx('الورشات', 'الورش')), (_Seg.custom, tr('التفصيل')), (_Seg.repairs, tx('التصليح', 'الإصلاح'))],
                    selected: _lockedTap ?? seg,
                    locked: {for (final s in _Seg.values) if (!open[s]!) s},
                    onLockedTap: (s) => setState(() => _lockedTap = s),
                    onChanged: (s) => setState(() {
                      _seg = s;
                      _lockedTap = null;
                    }),
                  );
    ref.watch(landscapeProvider);
    // The Saudi base: a search icon by the title, as on «الزبائن».
    final canSearch = ref.watch(saudiModeProvider) && anyOpen;
    final q = canSearch ? workshopQuery(_q) : '';
    final c = context.shop;
    final heading = Text(tr('الورشة'), style: Theme.of(context).textTheme.headlineLarge);
    final title = !canSearch
        ? heading
        : Row(
            children: [
              Expanded(child: heading),
              QuietIcon(Icons.search_rounded, key: const ValueKey('wsSearchOpen'), tooltip: tr('بحث'), onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _q = '';
              })),
            ],
          );
    final search = <Widget>[
      if (canSearch && _searching) ...[
        TextField(
          key: const ValueKey('wsSearch'),
          autofocus: true,
          onChanged: (v) => setState(() => _q = v),
          decoration: InputDecoration(
            hintText: tr('ابحث بالاسم أو الزبون أو الملاحظة'),
            prefixIcon: const Icon(Icons.search),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: c.line, width: .5)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: c.line, width: .5)),
          ),
        ),
        const SizedBox(height: 12),
      ],
    ];
    if (anyOpen && _lockedTap == null && isPhoneLandscape(context)) {
      final lead = [title, const SizedBox(height: 10), ...search, const BranchPicker(writes: true), segs];
      return SafeArea(
        bottom: false,
        child: switch (seg) {
          _Seg.workshops => WorkshopsView(lead: lead, query: q),
          _Seg.custom => OrdersView(key: const ValueKey('customOrders'), kind: OrderKind.custom, lead: lead, query: q),
          _Seg.repairs => OrdersView(key: const ValueKey('repairs'), kind: OrderKind.repair, lead: lead, query: q),
        },
      );
    }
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
                title,
                const SizedBox(height: 12),
                ...search,
                // Nothing opened for the shop: the workshop's faded look, as before.
                if (!anyOpen) ...[
                  LockedToolNote(tx('الورشة مقفلة لهذا المحل. هذا شكلها فقط، والأرقام أمثلة.', 'الورشة غير مفعّلة لهذا المحل. هذا عرض توضيحي فقط، والأرقام أمثلة.')),
                  LockedLook(message: tx('الورشة مقفلة لهذا المحل', 'الورشة غير مفعّلة لهذا المحل'), child: WorkshopLook()),
                ] else ...[
                  const BranchPicker(writes: true),
                  segs,
                  if (_lockedTap != null) ..._locked(_lockedTap!) else
                    FingerPager(
                      key: const ValueKey('workshopPager'),
                      tall: true,
                      enabled: ref.watch(saudiModeProvider),
                      gap: 32,
                      index: shown.index,
                      count: _Seg.values.length,
                      canGo: (i) => open[_Seg.values[i]]!,
                      onChanged: (i) => setState(() => _seg = _Seg.values[i]),
                      builder: (_, i) => switch (_Seg.values[i]) {
                        _Seg.workshops => WorkshopsView(query: q),
                        _Seg.custom => OrdersView(key: const ValueKey('customOrders'), kind: OrderKind.custom, query: q),
                        _Seg.repairs => OrdersView(key: const ValueKey('repairs'), kind: OrderKind.repair, query: q),
                      },
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _locked(_Seg s) => switch (s) {
    _Seg.workshops => [
      LockedToolNote(tx('الورشات مقفلة لهذا المحل. هذا شكلها فقط، والأرقام أمثلة.', 'الورش غير مفعّلة لهذا المحل. هذا عرض توضيحي فقط، والأرقام أمثلة.')),
      LockedLook(message: tx('الورشات مقفلة لهذا المحل', 'الورش غير مفعّلة لهذا المحل'), child: WorkshopLook()),
    ],
    _Seg.custom => [
      LockedToolNote(tx('التفصيل مقفل لهذا المحل. هذا شكله فقط، والأرقام أمثلة.', 'التفصيل غير مفعّل لهذا المحل. هذا عرض توضيحي فقط، والأرقام أمثلة.')),
      LockedLook(message: tx('التفصيل مقفل لهذا المحل', 'التفصيل غير مفعّل لهذا المحل'), child: OrdersLook(kind: OrderKind.custom)),
    ],
    _Seg.repairs => [
      LockedToolNote(tx('التصليح مقفل لهذا المحل. هذا شكله فقط، والأرقام أمثلة.', 'الإصلاح غير مفعّل لهذا المحل. هذا عرض توضيحي فقط، والأرقام أمثلة.')),
      LockedLook(message: tx('التصليح مقفل لهذا المحل', 'الإصلاح غير مفعّل لهذا المحل'), child: OrdersLook(kind: OrderKind.repair)),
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

List<_Ws> get _examples => [
  _Ws(tr('ورشة النور'), '17', '0933 000 111', 42.35, 61.50, tx('استلام مشغولات · 2026-11-04', 'استلام مشغولات · 2026-11-04')),
  _Ws(tr('ورشة الأمانة'), '08', null, 12.10, 18.00, tx('تسليم ذهب · 2026-11-02', 'تسليم ذهب · 2026-11-02')),
  _Ws(tr('معلم سامر'), null, '0944 000 222', 0, 0, tx('كشف مغلق · 2026-10-28', 'كشف مُغلق · 2026-10-28')),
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
          StatTile(label: tx('ذهب عند الورشات (غ)', 'الذهب لدى الورش (جم)'), value: f4(gold)),
          StatTile(label: tr('أجور مستحقة {0}', [DispCur.sym]), value: DispCur.amt(wage)),
        ]),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: TwoCols(
            PillButton(label: tr('+ حركة'), onPressed: () {}),
            PillButton(label: tr('+ ورشة'), kind: BtnKind.ghost, onPressed: () {}),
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
                  if (w.number != null) Badge2(tr('رقم الورشة {0}', [w.number])),
                ]),
                if (w.phone != null) Kv(tx('موبايل', 'جوال'), w.phone!),
                Kv(tx('ذهب عندها (غ)', 'الذهب لدى الورشة (جم)'), f4(w.gold)),
                Kv(tx('أجور عليك ${DispCur.sym}', tr('أجور مستحقة عليك {0}', [DispCur.sym])), DispCur.amt(w.wage)),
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
        title: tr('حركة ورشة'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegControl<int>(small: true, options: [(0, tx('تسليم ذهب', 'تسليم ذهب')), (1, tx('استلام مشغولات', 'استلام مشغولات')), (2, tr('دفع أجور'))], selected: 1, onChanged: (_) {}),
            TwoCols(
              Field(label: tr('الورشة'), child: SelectBox<int>(value: 0, items: [(0, tr('ورشة النور')), (1, tr('ورشة الأمانة'))], onChanged: (_) {})),
              Field(label: tr('العيار'), child: SelectBox<int>(value: 21, numeric: true, items: const [(18, '18'), (21, '21'), (24, '24')], onChanged: (_) {})),
            ),
            TwoCols(
              Field(label: tx('الوزن المستلم (غ)', 'الوزن المستلم (جم)'), child: ReadOnlyBox('20.40')),
              Field(label: tx('الذهب المكسور (غ)', 'الذهب المكسور (جم)'), child: ReadOnlyBox('0.35')),
            ),
            Field(label: tr(r'أجرة الورشة $'), child: ReadOnlyBox('30')),
            ResultBox(child: HeroBox(label: tx('المتبقي عند الورشة بعد هذه الحركة (غ)', 'المتبقي لدى الورشة بعد هذه الحركة (جم)'), child: NetText(21.60, text: f4(21.60)))),
            const SizedBox(height: 12),
            TwoCols(PillButton(label: tr('حفظ'), onPressed: () {}), PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: () {})),
          ],
        ),
      );
}
