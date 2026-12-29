import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/settings/domain/dates.dart' show hmOf, ymdOf;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';

import 'diamond_page.dart';
import 'shop_currency.dart';

const _targetKarats = [24, 22, 21, 18];

/// «تنبيه السعر»: the owner names a gold price and is told when gold gets there.
class OpportunityPage extends ConsumerWidget {
  const OpportunityPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final prices = ref.watch(pricesStateProvider).value;
    double? now(int k) => prices?.usdPerGram(k, Side.sell);
    final all = [...?ref.watch(priceTargetsProvider).value]..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));
    final waiting = all.where((t) => t.hitAt == null).toList(), hit = all.where((t) => t.hitAt != null).toList();
    Widget row(PriceTarget t) {
      final p = now(t.karat), done = t.hitAt != null;
      return ListRow(
        key: ValueKey('target_${t.id}'),
        leading: IconBox(t.down ? Icons.south_rounded : Icons.north_rounded, gold: done, soft: !done),
        title: tr('عيار {0} · {1}', [t.karat, LocalCur.money(t.usd)]),
        subtitle: done
            ? tr('وصل {0}', ['${ymdOf(t.hitAt!.toLocal())} · ${hmOf(t.hitAt!.toLocal())}'])
            : p == null
            ? null
            : tr('السعر الآن {0} · يبقى {1}', [LocalCur.n2(p), LocalCur.n2((p - t.usd).abs())]),
        trailing: IconButton(
          tooltip: tr('حذف'),
          icon: Icon(Icons.close_rounded, size: 20, color: c.label),
          onPressed: () => ref.read(dataBackendProvider).diamond?.deleteTarget(t.id),
        ),
      );
    }

    return DiamondPage(
      title: opportunityName,
      start: [
        ShopCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CardTitle(gx('سعر الجرام الآن')),
              Row(
                children: [
                  for (final k in _targetKarats) ...[
                    if (k != _targetKarats.first) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                        decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.line, width: .5)),
                        child: Column(
                          children: [
                            Text(tr('عيار {0}', [k]), style: TextStyle(fontSize: 12, color: c.label)),
                            FittedBox(child: Text(now(k) == null ? '—' : LocalCur.n2(now(k)), style: numberStyle(c, size: 15).copyWith(color: c.value))),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        PillButton(tr('سعر جديد أنتظره'), block: true, onPressed: () => showShopSheet<void>(context, (_) => const _TargetForm())),
        const SizedBox(height: 16),
      ],
      end: [
        if (all.isEmpty) ShopCard(child: Center(child: Text(tr('لا توجد أسعار تنتظرها'), style: TextStyle(color: c.label)))),
        if (hit.isNotEmpty) ...[_Head(tr('وصل إليها السعر')), ListCard(children: hit.map(row).toList())],
        if (waiting.isNotEmpty) ...[_Head(tr('بانتظار السعر')), ListCard(children: waiting.map(row).toList())],
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 8), child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: context.shop.label)));
}

class _TargetForm extends ConsumerStatefulWidget {
  const _TargetForm();

  @override
  ConsumerState<_TargetForm> createState() => _TargetFormState();
}

class _TargetFormState extends ConsumerState<_TargetForm> {
  final _price = TextEditingController();
  int _karat = 21;
  bool _down = true;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final usd = LocalCur.parse(_price.text);
    if (!(usd.isFinite && usd > 0)) return showToast(context, tr('أدخل سعراً صحيحاً'));
    final t = PriceTarget.create(karat: _karat, down: _down, usd: usd);
    final now = ref.read(pricesStateProvider).value?.usdPerGram(_karat, Side.sell);
    if (now != null && t.reachedBy(now)) return showToast(context, tr('السعر الآن {0}، وقد وصل إليه', [LocalCur.money(now)]));
    try {
      keepShopCurrency(ref);
      await ref.read(dataBackendProvider).diamond?.saveTarget(t);
      if (mounted) Navigator.of(context).pop();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(tr('سعر جديد أنتظره')),
      Seg<int>(options: [for (final k in _targetKarats) (k, tr('عيار {0}', [k]))], value: _karat, onChanged: (v) => setState(() => _karat = v)),
      const SizedBox(height: 12),
      Seg<bool>(options: [(true, tr('عندما ينخفض إلى')), (false, tr('عندما يرتفع إلى'))], value: _down, onChanged: (v) => setState(() => _down = v)),
      const SizedBox(height: 16),
      LabeledField(label: gx('سعر الجرام {0}', [LocalCur.sym]), controller: _price, numeric: true, fieldKey: const ValueKey('targetPrice')),
      PillButton(tr('حفظ'), block: true, onPressed: _save),
    ],
  );
}
