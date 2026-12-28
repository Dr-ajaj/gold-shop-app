import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customers_logic.dart' show waPhone;
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'customer_field.dart';
import 'diamond_page.dart';

/// The ready WhatsApp text of [kind]; the owner can change it before sending.
String occasionMessage(OccasionKind kind, String customer, String shop) {
  // To the customer, so always Arabic, like the invoice.
  return Terms.inArabic(() {
    final wish = switch (kind) {
      OccasionKind.birthday => tr('كل عام وأنتم بخير يا {0}، نهنئكم بعيد ميلادكم ونتمنى لكم عاماً سعيداً.', [customer]),
      OccasionKind.wedding => tr('كل عام وأنتم بخير يا {0}، نهنئكم بذكرى زواجكم ونتمنى لكم دوام السعادة.', [customer]),
      OccasionKind.newborn => tr('نهنئكم يا {0} بذكرى مولودكم، جعله الله من الصالحين.', [customer]),
      OccasionKind.other => tr('كل عام وأنتم بخير يا {0}، نهنئكم بمناسبتكم ونتمنى لكم دوام الفرح.', [customer]),
    };
    return '$wish\n${tr('يسعدنا استقبالكم في {0}.', [shop])}';
  });
}

/// Months for «12 آذار» (Levant names in the Syrian market, as the rest of
/// the app; the Saudi one reads the same list through [tr]).
String occasionDay(Occasion o) => '${o.day} ${monthsAr[o.month - 1]}';

/// «اليوم» / «غداً» / «بعد 6 أيام».
String daysLeftWords(int d) => switch (d) {
  0 => Terms.english ? 'Today' : tr('اليوم'),
  1 => tr('غداً'),
  2 => tr('بعد يومين'),
  _ => d <= 10 ? tr('بعد {0} أيام', [d]) : tr('بعد {0} يوماً', [d]),
};

/// «مناسباتك» (the `vip` switch): the customers' days and the shop's own,
/// nearest first, with the days left. Who buys most moved to «العملاء».
class VipPage extends ConsumerWidget {
  const VipPage({super.key});

  Future<void> _write(WidgetRef ref, Occasion o, Customer c) async {
    final text = occasionMessage(o.kind, c.name, ref.read(shopConfigProvider).nameAr);
    await launchUrl(Uri.parse('https://wa.me/${waPhone(c.phone)}?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, Occasion o, String title) async {
    final ok = await confirmDialog(context, title: tr('حذف المناسبة'), message: '$title · ${occasionDay(o)}', confirmLabel: tr('حذف'), danger: true);
    if (ok) await ref.read(dataBackendProvider).diamond?.deleteOccasion(o.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.shop;
    final today = ref.watch(todayProvider);
    final customers = ref.watch(shopCustomersProvider).value ?? const <Customer>[];
    final byId = {for (final x in customers) x.id: x};
    final day = DateTime.parse(today);
    final near = [
      for (final o in ref.watch(occasionsProvider).value ?? const <Occasion>[])
        if (o.own)
          (o: o, who: null, title: o.name, left: o.daysLeft(day))
        else if (byId[o.customerId] case final who?)
          (o: o, who: who, title: who.name, left: o.daysLeft(day)),
    ]..sort((a, b) => a.left.compareTo(b.left));
    return DiamondPage(
      title: tr('مناسبات قادمة'),
      start: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PillButton(tr('+ إضافة مناسبة'), key: const ValueKey('occasionAdd'), block: true, onPressed: () => showShopSheet<void>(context, (_) => const _OccasionForm())),
        ),
        if (near.isEmpty) ShopCard(child: Center(child: Text(tr('لا توجد مناسبات محفوظة'), style: TextStyle(color: c.label)))),
        if (near.isNotEmpty)
          ListCard(
            children: [
              for (final x in near)
                ListRow(
                  key: ValueKey('occasion_${x.o.id}'),
                  leading: _DaysBadge(left: x.left),
                  title: x.title,
                  subtitle: '${x.o.own ? tr('مناسبة المحل') : x.o.kind.labelAr} · ${occasionDay(x.o)}',
                  chevron: false,
                  onTap: () => _remove(context, ref, x.o, x.title),
                  trailing: x.who == null || x.who!.phone.trim().isEmpty ? null : PillButton(tr('واتساب'), kind: BtnKind.wa, size: BtnSize.xs, onPressed: () => _write(ref, x.o, x.who!)),
                ),
            ],
          ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// The days left, big, in a rounded square (gold within a week).
class _DaysBadge extends StatelessWidget {
  const _DaysBadge({required this.left});
  final int left;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final soon = left <= 7;
    final fg = soon ? c.onPrimary : c.value;
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: soon ? c.primary : c.soft, borderRadius: BorderRadius.circular(14), border: soon ? null : Border.all(color: c.line, width: .5)),
      child: left == 0
          ? Semantics(label: daysLeftWords(0), child: Icon(Icons.celebration_outlined, size: 22, color: fg))
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$left', style: numberStyle(c, size: 17).copyWith(color: fg, height: 1.05)),
                Text(left == 1 ? tr('يوم') : left == 2 ? tr('يومان') : left <= 10 ? tr('أيام') : tr('يوماً'), style: TextStyle(fontSize: 10, height: 1.1, color: fg)),
              ],
            ),
    );
  }
}

/// Whose occasion: a customer's, or another of the shop's own.
enum _Whose { customer, own }

class _OccasionForm extends ConsumerStatefulWidget {
  const _OccasionForm();

  @override
  ConsumerState<_OccasionForm> createState() => _OccasionFormState();
}

class _OccasionFormState extends ConsumerState<_OccasionForm> {
  _Whose _whose = _Whose.customer;
  Customer? _who;
  OccasionKind _kind = OccasionKind.birthday;
  final _name = TextEditingController();
  late String _date = ref.read(todayProvider);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final p = _date.split('-').map(int.parse).toList();
    final Occasion o;
    if (_whose == _Whose.customer) {
      final who = _who;
      if (who == null) return showToast(context, tr('اختر العميل'));
      o = Occasion.create(customerId: who.id, kind: _kind, month: p[1], day: p[2]);
    } else {
      if (_name.text.trim().isEmpty) return showToast(context, tr('اكتب اسم المناسبة'));
      o = Occasion.create(kind: OccasionKind.other, name: _name.text, month: p[1], day: p[2]);
    }
    try {
      await ref.read(dataBackendProvider).diamond?.saveOccasion(o);
      if (mounted) Navigator.of(context).pop();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('مناسبة جديدة')),
        Seg<_Whose>(
          key: const ValueKey('occasionWhose'),
          options: [(_Whose.customer, tr('مناسبة عميل')), (_Whose.own, tr('مناسبة أخرى'))],
          value: _whose,
          onChanged: (v) => setState(() => _whose = v),
        ),
        const SizedBox(height: 14),
        if (_whose == _Whose.customer) ...[
          CustomerField(chosen: _who?.id, onChanged: (x) => setState(() => _who = x)),
          DropdownButtonFormField<OccasionKind>(
            key: const ValueKey('occasionKind'),
            initialValue: _kind,
            decoration: InputDecoration(labelText: tr('نوع المناسبة'), floatingLabelBehavior: FloatingLabelBehavior.always),
            items: [
              for (final k in const [OccasionKind.birthday, OccasionKind.wedding, OccasionKind.other])
                DropdownMenuItem(value: k, child: Text(k == OccasionKind.other ? tr('أخرى') : k.labelAr)),
            ],
            onChanged: (v) => _kind = v ?? _kind,
          ),
          const SizedBox(height: 12),
        ] else
          LabeledField(label: tr('اسم المناسبة'), controller: _name, hint: tr('مثلاً: ذكرى افتتاح المحل'), fieldKey: const ValueKey('occasionName')),
        DateField(label: tr('التاريخ'), value: _date, first: DateTime(1930), onChanged: (d) => setState(() => _date = d)),
        PillButton(tr('حفظ'), key: const ValueKey('occasionSave'), block: true, onPressed: _save),
      ],
    );
  }
}
