import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/numbers.dart' show StatCard, StatGrid;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/settings/domain/stock_logic.dart';
import 'package:gold_shop_app/features/settings/settings_providers.dart' show allPurchasesProvider, allSalesProvider, stockOpeningProvider;
import 'package:gold_shop_app/features/settings/widgets/kit.dart' hide StatTile;
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart';
import 'seasons.dart';
import 'package:gold_shop_app/features/workshop/workshop_providers.dart' show toolGramsProvider;

/// One season of the list: a built-in one ([season]) or the shop's own ([own]).
class _Pick {
  const _Pick.builtIn(Season this.season) : own = null;
  const _Pick.own(CustomSeason this.own) : season = null;
  final Season? season;
  final CustomSeason? own;

  String get key => season?.name ?? 'own:${own!.id}';
  String get label => season?.label ?? own!.name;

  /// The turn running on [today] or the next one, and the last one that
  /// ended; a season of the shop's own has one turn.
  ({SeasonDays? next, SeasonDays? last}) turns(String today) {
    if (season case final s?) return seasonTurns(s, today);
    final d = own!.days;
    return d.to.compareTo(today) < 0 ? (next: null, last: d) : (next: d, last: null);
  }

  /// The days whose sales are counted: the last turn, or the running one so far.
  SeasonDays? counted(String today) {
    final (:next, :last) = turns(today);
    if (season != null) return last;
    if (last != null) return last;
    if (next != null && next.from.compareTo(today) <= 0) return SeasonDays(next.from, today);
    return null;
  }
}

/// «مبيعات المواسم»: what Ramadan, the two Eids and the shop's own seasons
/// sold, and what is missing now to be ready for the next one.
class SeasonsPage extends ConsumerStatefulWidget {
  const SeasonsPage({super.key});

  @override
  ConsumerState<SeasonsPage> createState() => _SeasonsPageState();
}

class _SeasonsPageState extends ConsumerState<SeasonsPage> {
  String? _picked;

  Future<void> _save(List<CustomSeason> list) async {
    final prefs = ref.read(shopSettingsProvider).value ?? const ShopSettings();
    try {
      await ref.read(settingsRepoProvider).save(prefs.withCustomSeasons(list));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _add(List<CustomSeason> list) async {
    final added = await showShopSheet<CustomSeason>(context, (_) => const _SeasonForm());
    if (added == null) return;
    await _save([...list, added]);
    if (mounted) setState(() => _picked = 'own:${added.id}');
  }

  Future<void> _remove(List<CustomSeason> list, CustomSeason s) async {
    final ok = await confirmDialog(context, title: tr('حذف الموسم'), message: s.name, confirmLabel: tr('حذف'), danger: true);
    if (!ok) return;
    await _save([for (final x in list) if (x.id != s.id) x]);
    if (mounted && _picked == 'own:${s.id}') setState(() => _picked = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final today = ref.watch(todayProvider);
    final branches = watchBranches(ref);
    final own = (ref.watch(shopSettingsProvider).value ?? const ShopSettings()).customSeasons;
    final picks = [for (final s in Season.values) _Pick.builtIn(s), for (final s in own) _Pick.own(s)];
    final nearest = nearestSeason(today);
    final pick = picks.where((p) => p.key == _picked).firstOrNull ?? picks.firstWhere((p) => p.season == nearest);
    bool mine(String id) => branches?.visible(id) ?? true;
    final sales = [for (final s in ref.watch(allSalesProvider).value ?? const <Sale>[]) if (mine(s.id)) s];
    final purchases = [for (final p in ref.watch(allPurchasesProvider).value ?? const <Purchase>[]) if (mine(p.id)) p];
    final stock = stockLines(opening: ref.watch(stockOpeningProvider).value ?? const {}, purchases: purchases, sales: sales, moved: (k) => branches?.moved(k, branches.view) ?? 0, tools: branches?.view == null ? ref.watch(toolGramsProvider) : null);
    final (:next, last: _) = pick.turns(today);
    final counted = pick.counted(today);
    final r = counted == null ? null : SeasonReport.of(sales, counted);
    final empty = r == null || r.count == 0;
    final needs = empty || pick.own != null ? const <({int karat, double sold, double have, double need})>[] : seasonNeeds(r, stock);
    final wait = next == null ? null : daysUntil(next.from, today);
    Widget small(String t) => Text(t, style: TextStyle(fontSize: 13, color: c.label));
    String grams(_Pick p) {
      final d = p.counted(today);
      if (d == null) return '—';
      final g = SeasonReport.of(sales, d).grams;
      return gx('{0} جم', [f2(g)]);
    }

    return DiamondPage(
      title: seasonsName,
      start: [
        const BranchPicker(),
        // Every season with what it sold; a tap opens it below.
        ListCard(
          children: [
            for (final p in picks)
              ListRow(
                key: ValueKey('season_${p.key}'),
                leading: IconBox(p.own == null ? Icons.nightlight_round : Icons.event_outlined, gold: p.key == pick.key, soft: p.key != pick.key),
                title: p.label,
                subtitle: switch (p.own) {
                  final s? => '${s.from} ← ${s.to}',
                  null => p.turns(today).last == null ? tr('لا يوجد موسم سابق') : tr('الموسم الماضي'),
                },
                trailing: Text(grams(p), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.value)),
                chevron: false,
                onTap: () => setState(() => _picked = p.key),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: PillButton(tr('+ موسم خاص'), key: const ValueKey('seasonAdd'), kind: BtnKind.ghost, block: true, onPressed: () => _add(own)),
        ),
        if (next != null && wait != null && wait > 0)
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                small(tr('{0} يبدأ بعد', [pick.label])),
                const SizedBox(height: 4),
                Text(tr('{0} يوماً', [wait]), key: const ValueKey('seasonWait'), style: numberStyle(c, size: 34).copyWith(color: c.value)),
                const SizedBox(height: 4),
                small(pick.own == null ? tr('{0} حسب تقويم أم القرى', [next.from]) : next.from),
              ],
            ),
          ),
      ],
      end: [
        if (empty)
          ShopCard(
            child: Center(
              child: Text(
                pick.own != null && counted == null ? tr('يبدأ الموسم بعد. ستظهر مبيعاته هنا في أيامه.') : tr('لا توجد مبيعات مسجلة من الموسم الماضي. سجّل مبيعات هذا الموسم لتظهر المقارنة في الموسم القادم.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.label, height: 1.6),
              ),
            ),
          )
        else ...[
          ShopCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardTitle(pick.own == null ? tr('{0} الماضي', [pick.label]) : pick.label),
                StatGrid(
                  children: [
                    StatCard(label: tr('الوزن المباع'), value: f2(r.grams), unit: gx('جم')),
                    StatCard(label: tr('عدد العمليات'), value: fCount(r.count)),
                  ],
                ),
                if (r.times case final t? when !NumMask.on) ...[
                  const SizedBox(height: 10),
                  small(tr('مبيعات اليوم الواحد كانت {0} ضعف الأيام العادية', [t.toStringAsFixed(1)])),
                ],
              ],
            ),
          ),
          if (needs.isNotEmpty)
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('جهّز بضاعتك')),
                  for (final n in needs)
                    KaratBar(
                      karat: n.karat,
                      sub: gx('بيع {0} جم · لديك {1} جم', [f2(n.sold), f2(n.have)]),
                      value: n.need > 0 ? gx('{0} جم', [f2(n.need)]) : tr('يكفي'),
                      valueSub: n.need > 0 ? tr('ناقص') : null,
                      fraction: NumMask.on ? 0 : n.have / n.sold,
                      color: n.need > 0 ? c.value : c.ok,
                    ),
                ],
              ),
            ),
          if (r.names.isNotEmpty)
            ShopCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardTitle(tr('الأكثر مبيعاً في الموسم')),
                  for (final (name, g) in r.names) NameBar(name: name, value: gx('{0} جم', [f2(g)]), fraction: NumMask.on ? 0 : g / r.names.first.$2),
                ],
              ),
            ),
        ],
        if (pick.own case final s?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: PillButton(tr('حذف هذا الموسم'), key: const ValueKey('seasonRemove'), kind: BtnKind.danger, block: true, onPressed: () => _remove(own, s)),
          ),
      ],
    );
  }
}

/// A season of the shop's own: its name and first and last days.
class _SeasonForm extends ConsumerStatefulWidget {
  const _SeasonForm();

  @override
  ConsumerState<_SeasonForm> createState() => _SeasonFormState();
}

class _SeasonFormState extends ConsumerState<_SeasonForm> {
  final _name = TextEditingController();
  late String _from = ref.read(todayProvider);
  late String _to = isoDate(DateTime.parse('${_from}T00:00:00Z').add(const Duration(days: 9)));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return showToast(context, tr('اكتب اسم الموسم'));
    if (_to.compareTo(_from) < 0) return showToast(context, tr('تاريخ النهاية قبل البداية'));
    Navigator.of(context).pop(CustomSeason(id: newId(), name: name, from: _from, to: _to));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('موسم جديد')),
        LabeledField(label: tr('اسم الموسم'), controller: _name, hint: tr('مثلاً: موسم الأعراس'), fieldKey: const ValueKey('seasonName')),
        DateField(label: tr('من'), value: _from, first: DateTime(2020), onChanged: (d) => setState(() => _from = d)),
        DateField(label: tr('إلى'), value: _to, first: DateTime(2020), onChanged: (d) => setState(() => _to = d)),
        PillButton(tr('حفظ'), key: const ValueKey('seasonSave'), block: true, onPressed: _done),
      ],
    );
  }
}
