import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/providers.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/customers/customer_detail_screen.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart' show matchCustomers;
import 'package:gold_shop_app/features/customers/customers_logic.dart' show waPhone;
import 'package:gold_shop_app/features/settings/settings_providers.dart';
import 'package:gold_shop_app/features/settings/widgets/kit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'diamond_logic.dart';
import 'diamond_page.dart';

/// All customers of the shop, by id.
final _customersProvider = StreamProvider<List<Customer>>((ref) => ref.watch(customersRepoProvider).watchCustomers());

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

/// «كبار العملاء»: who buys most, and whose day is near.
class VipPage extends ConsumerStatefulWidget {
  const VipPage({super.key});

  @override
  ConsumerState<VipPage> createState() => _VipPageState();
}

class _VipPageState extends ConsumerState<VipPage> {
  bool _year = true;

  Future<void> _write(Occasion o, Customer c) async {
    final text = occasionMessage(o.kind, c.name, ref.read(shopConfigProvider).nameAr);
    await launchUrl(Uri.parse('https://wa.me/${waPhone(c.phone)}?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final today = ref.watch(todayProvider);
    final customers = ref.watch(_customersProvider).value ?? const <Customer>[];
    final best = bestCustomers(customers, ref.watch(allSalesProvider).value ?? const [], since: _year ? '${today.substring(0, 4)}-01-01' : '').take(10).toList();
    final byId = {for (final x in customers) x.id: x};
    final day = DateTime.parse(today);
    final near = [
      for (final o in ref.watch(occasionsProvider).value ?? const <Occasion>[])
        if (byId[o.customerId] case final who?) (o: o, who: who, left: o.daysLeft(day)),
    ]..sort((a, b) => a.left.compareTo(b.left));
    String when(int d) => switch (d) {
      0 => Terms.english ? 'Today' : tr('اليوم'),
      1 => tr('غداً'),
      2 => tr('بعد يومين'),
      _ => d <= 10 ? tr('بعد {0} أيام', [d]) : tr('بعد {0} يوماً', [d]),
    };
    return DiamondPage(
      title: tr('كبار العملاء'),
      start: [
        _Head(tr('المناسبات القادمة'), action: tr('إضافة'), onTap: customers.isEmpty ? null : () => showShopSheet<void>(context, (_) => _OccasionForm(customers))),
        if (near.isEmpty) ShopCard(child: Center(child: Text(tr('لا توجد مناسبات محفوظة'), style: TextStyle(color: c.label)))),
        if (near.isNotEmpty)
          ListCard(
            children: [
              for (final x in near.take(8))
                ListRow(
                  key: ValueKey('occasion_${x.o.id}'),
                  leading: IconBox(switch (x.o.kind) { OccasionKind.birthday => Icons.cake_outlined, OccasionKind.wedding => Icons.favorite_border, OccasionKind.newborn => Icons.child_care, OccasionKind.other => Icons.celebration_outlined }, gold: x.left <= 7, soft: x.left > 7),
                  title: x.who.name,
                  subtitle: '${x.o.kind.labelAr} · ${when(x.left)}',
                  chevron: false,
                  onTap: () => _remove(x.o, x.who),
                  trailing: x.who.phone.trim().isEmpty ? null : PillButton(tr('واتساب'), kind: BtnKind.wa, size: BtnSize.xs, onPressed: () => _write(x.o, x.who)),
                ),
            ],
          ),
        const SizedBox(height: 16),
      ],
      end: [
        _Head(tr('الأكثر شراءً')),
        Seg<bool>(options: [(true, tr('هذه السنة')), (false, tr('كل المدة'))], value: _year, onChanged: (v) => setState(() => _year = v)),
        const SizedBox(height: 12),
        if (best.isEmpty) ShopCard(child: Center(child: Text(tr('لا توجد مبيعات بأسماء عملاء'), style: TextStyle(color: c.label)))),
        if (best.isNotEmpty)
          ListCard(
            children: [
              for (final (i, w) in best.indexed)
                ListRow(
                  key: ValueKey('vip_${w.customer.id}'),
                  leading: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: i < 3 ? c.value : c.soft, shape: BoxShape.circle),
                    child: Text('${i + 1}', style: numberStyle(c, size: 15).copyWith(color: i < 3 ? c.card : c.value)),
                  ),
                  title: w.customer.name,
                  subtitle: tr('المشتريات {0} · {1} جم', [fCount(w.count), f2(w.grams)]),
                  trailing: Text(wholeMoneySym(w.usd), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.value)),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CustomerDetailScreen(customerId: w.customer.id))),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _remove(Occasion o, Customer who) async {
    final ok = await confirmDialog(context, title: tr('حذف المناسبة'), message: '${who.name} · ${o.kind.labelAr} · ${o.day}/${o.month}', confirmLabel: tr('حذف'), danger: true);
    if (ok) await ref.read(dataBackendProvider).diamond?.deleteOccasion(o.id);
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text, {this.action, this.onTap});
  final String text;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
    child: SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: context.shop.value))),
          if (action != null) PillButton(action!, kind: BtnKind.ghost, size: BtnSize.xs, onPressed: onTap),
        ],
      ),
    ),
  );
}

class _OccasionForm extends ConsumerStatefulWidget {
  const _OccasionForm(this.customers);
  final List<Customer> customers;

  @override
  ConsumerState<_OccasionForm> createState() => _OccasionFormState();
}

class _OccasionFormState extends ConsumerState<_OccasionForm> {
  final _name = TextEditingController();
  Customer? _who;
  OccasionKind _kind = OccasionKind.birthday;
  late String _date = ref.read(todayProvider);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final who = _who;
    if (who == null) return showToast(context, tr('اختر العميل'));
    final p = _date.split('-').map(int.parse).toList();
    try {
      await ref.read(dataBackendProvider).diamond?.saveOccasion(Occasion.create(customerId: who.id, kind: _kind, month: p[1], day: p[2]));
      if (mounted) Navigator.of(context).pop();
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _who != null || _name.text.trim().isEmpty ? const <Customer>[] : matchCustomers(widget.customers, _name.text).take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(tr('مناسبة جديدة')),
        LabeledField(label: tr('العميل'), controller: _name, hint: tr('الاسم أو رقم الجوال'), fieldKey: const ValueKey('occasionCustomer'), onChanged: (_) => setState(() => _who = null)),
        if (found.isNotEmpty) ...[
          ListCard(
            children: [
              for (final x in found)
                ListRow(
                  title: x.name,
                  subtitle: x.phone,
                  subtitleLtr: true,
                  chevron: false,
                  onTap: () => setState(() {
                    _who = x;
                    _name.text = x.name;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        DropdownButtonFormField<OccasionKind>(
          key: const ValueKey('occasionKind'),
          initialValue: _kind,
          decoration: InputDecoration(labelText: tr('المناسبة'), floatingLabelBehavior: FloatingLabelBehavior.always),
          items: [for (final k in OccasionKind.values) DropdownMenuItem(value: k, child: Text(k.labelAr))],
          onChanged: (v) => _kind = v ?? _kind,
        ),
        const SizedBox(height: 12),
        DateField(label: tr('التاريخ'), value: _date, first: DateTime(1930), onChanged: (d) => setState(() => _date = d)),
        PillButton(tr('حفظ'), block: true, onPressed: _save),
      ],
    );
  }
}
