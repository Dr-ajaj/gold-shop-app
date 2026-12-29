/// «التفصيل» (custom orders) and «التصليح» (repairs) segments: one list each,
/// open orders first (by due date), delivered ones at the bottom, faded.
/// Dar Dahab: delivering does NOT record a sale. The Saudi base: delivering
/// opens the delivery sheet (`order_delivery_sheet.dart`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/layout/landscape.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/branches/branch_widgets.dart';
import 'package:gold_shop_app/features/customers/customer_picker.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart' show customersProvider, selKaratProvider;
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'order_delivery_sheet.dart';
import 'workshop_providers.dart';

/// «المدفوع مقدماً» on the Saudi base for both kinds (the owner, 2026-12-28:
/// a customer may pay everything upfront, so not «العربون»); Dar Dahab keeps
/// its words.
String upfrontLabel(bool repair, String sym) => HomeShop.saudi
    ? tr('المدفوع مقدماً {0}', [sym])
    : repair
    ? tx('مدفوع سلف $sym', tr('مدفوع مقدماً {0}', [sym]))
    : tr('العربون {0}', [sym]);

/// Button that moves an order to its next status.
String nextStepLabel(OrderStatus s) => switch (s) {
  OrderStatus.fresh => tx('بعتو للورشة', 'إرسال إلى الورشة'),
  OrderStatus.atWorkshop => tx('أصبح جاهزاً', 'أصبح جاهزاً'),
  OrderStatus.ready => tx('تسليم للزبون', 'تسليم للعميل'),
  OrderStatus.delivered => '',
};

class OrdersView extends ConsumerStatefulWidget {
  const OrdersView({super.key, required this.kind, this.lead, this.query = ''});

  /// «بحث» (lower-cased): only the orders that match.
  final String query;

  /// Phone held sideways: the page's head, above this view's own on the start pane.
  final List<Widget>? lead;
  final OrderKind kind;
  @override
  ConsumerState<OrdersView> createState() => _OrdersViewState();
}

class _OrdersViewState extends ConsumerState<OrdersView> {
  /// Open form: null = closed; (order: null) = new.
  ({ShopOrder? order})? _form;
  final _formKey = GlobalKey();

  bool get _repair => widget.kind == OrderKind.repair;

  void _open(ShopOrder? o) {
    setState(() => _form = (order: o));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _formKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 300));
    });
  }

  Future<void> _advance(ShopOrder o) async {
    final next = o.status.next;
    if (next == null) return;
    if (next == OrderStatus.delivered && HomeShop.saudi) {
      if (refuseHiddenWrite(context)) return;
      await showDeliverySheet(context, o);
      return;
    }
    if (next == OrderStatus.delivered) {
      final ok = await askConfirm(
        context,
        title: _repair ? tx('تسليم التصليح', 'تسليم الإصلاح') : tr('تسليم الطلب'),
        message: tx('هل استلم الزبون «${o.title}»؟\nلا يُسجَّل التسليم كعملية بيع. سجّل عملية البيع من المبيعات عند الحاجة', tr('هل استلم العميل «{0}»؟\nلا يُسجَّل التسليم كعملية بيع. سجّل عملية البيع من المبيعات عند الحاجة', [o.title])),
        okText: tx('تسلّم', 'تم التسليم'),
      );
      if (!ok || !mounted) return;
    }
    if (refuseHiddenWrite(context)) return;
    try {
      await ref.read(ordersRepoProvider).save(o.copyWith(status: next));
      if (mounted) showToast(context, '${next.label} ✓');
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  Future<void> _delete(ShopOrder o) async {
    final ok = await askConfirm(
      context,
      title: _repair ? tx('حذف التصليح', 'حذف الإصلاح') : tr('حذف الطلب'),
      message: tx('هل تريد حذف «${o.title}»؟', tr('هل تريد حذف «{0}»؟', [o.title])),
      okText: tr('حذف'),
      danger: true,
    );
    if (!ok || !mounted || refuseHiddenWrite(context)) return;
    try {
      await ref.read(ordersRepoProvider).delete(o.id);
      if (mounted) showToast(context, tr('تم الحذف ✓'));
    } on DataException catch (e) {
      if (mounted) showToast(context, e.messageAr);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(numbersMaskedProvider)) return const HiddenDataCard();
    final list = ref.watch(shopOrdersProvider(widget.kind)).value ?? const <ShopOrder>[];
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final shops = ref.watch(workshopsProvider).value ?? const <Workshop>[];
    final today = ref.watch(todayProvider);
    final names = {for (final c in customers) c.id: c.name};
    final wsNames = {for (final w in shops) w.id: w.name};
    final open = list.where((o) => o.status != OrderStatus.delivered).toList();
    final done = list.where((o) => o.status == OrderStatus.delivered).toList();
    final q = widget.query;
    final shown = [
      for (final o in [...open, ...done])
        if (orderMatches(o, q, customer: o.customerId == null ? null : names[o.customerId], workshop: o.workshopId == null ? null : wsNames[o.workshopId])) o,
    ];
    final f = _form;
    final branches = watchBranches(ref);
    // An order goes to a workshop of its own branch.
    final formBranch = branches == null ? null : (f?.order == null ? branches.writeBranch : branches.of(f!.order!.id));
    final head = <Widget>[
        StatGrid(tiles: [
          StatTile(label: _repair ? tx('تصليحات مفتوحة', 'طلبات إصلاح مفتوحة') : tr('طلبات مفتوحة'), value: fCount(open.length)),
          StatTile(label: tx('المتبقي على الزبائن ${DispCur.sym}', tr('المتبقي على العملاء {0}', [DispCur.sym])), value: DispCur.amt(open.fold<double>(0, (a, o) => a + o.remaining))),
        ]),
        const SizedBox(height: 12),
        if (f == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: PillButton(
              key: ValueKey(_repair ? 'addRepair' : 'addCustom'),
              label: _repair ? tx('+ تصليح', '+ طلب إصلاح') : tr('+ طلب تفصيل'),
              onPressed: () => _open(null),
            ),
          ),
    ];
    final rows = <Widget>[
        if (f != null)
          OrderFormCard(
            key: _formKey,
            kind: widget.kind,
            editing: f.order,
            workshops: [for (final w in shops) if (formBranch == null || branches!.of(w.id) == formBranch) w],
            onClose: () => setState(() => _form = null),
          ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
            child: Center(child: SmallText(_repair ? tx('لا توجد تصليحات', 'لا توجد طلبات إصلاح') : tx('لا توجد طلبات تفصيل', 'لا توجد طلبات تفصيل'), size: 16)),
          ),
        if (list.isNotEmpty && widget.query.isNotEmpty && shown.isEmpty)
          Padding(
            key: const ValueKey('ordersNoMatch'),
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
            child: Center(child: SmallText(tr('لا نتائج للبحث'), size: 16)),
          ),
        ...byBranch(context, branches, shown, (o) => o.id, (o) => OrderCard(
            order: o,
            customer: o.customerId == null ? null : names[o.customerId],
            workshop: o.workshopId == null ? null : wsNames[o.workshopId],
            today: today,
            onNext: () => _advance(o),
            // Delivered on the Saudi base: its sale or debt is recorded, so
            // the order is not edited any more.
            onEdit: HomeShop.saudi && o.settled ? null : () => _open(o),
            onDelete: () => _delete(o),
          )),
    ];
    if (widget.lead != null) return LandPanes(start: [...widget.lead!, ...head], end: rows);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...head, ...rows]);
  }
}

/// One order / repair card. Overdue ones get the warning tone; delivered
/// ones are faded.
class OrderCard extends StatelessWidget {
  const OrderCard({
    super.key,
    required this.order,
    required this.customer,
    required this.workshop,
    required this.today,
    required this.onNext,
    required this.onEdit,
    required this.onDelete,
  });
  final ShopOrder order;
  final String? customer, workshop;
  final String today;
  final VoidCallback onNext, onDelete;

  /// Null: no «تعديل» (a delivered order on the Saudi base).
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final o = order;
    final books = HomeShop.saudi;
    final repair = o.kind == OrderKind.repair;
    final late = o.overdue(today);
    final delivered = o.status == OrderStatus.delivered;
    final (bg, fg) = switch (o.status) {
      OrderStatus.fresh => (c.soft, c.value),
      OrderStatus.atWorkshop => (c.soft, c.primaryPress),
      OrderStatus.ready => (const Color(0xFFE5EAD9), c.ok),
      OrderStatus.delivered => (c.soft, c.label),
    };
    final card = Container(
      key: ValueKey('order-${o.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: late ? c.danger : c.line, width: late ? 1 : .5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: Text(o.title, style: TextStyle(fontWeight: FontWeight.w700, color: c.text))),
            if (late) ...[
              Badge2(tr('متأخر'), bg: const Color(0xFFF3E3D6), fg: c.danger),
              const SizedBox(width: 6),
            ],
            Badge2(o.status.label, bg: bg, fg: fg),
          ]),
          Kv(tx('الزبون', 'العميل'), customer ?? '—', numeric: false),
          if (o.karat != null) Kv(tr('العيار'), '${o.karat}'),
          if (o.weight > 0) Kv(repair ? tx('الوزن (غ)', 'الوزن (جم)') : tx('الوزن التقريبي (غ)', 'الوزن التقريبي (جم)'), f2(o.weight)),
          if (repair && o.problem.isNotEmpty) Kv(tr('المشكلة'), o.problem, numeric: false),
          if (repair) ...[
            if (o.price > 0) Kv(tr('الأجرة {0}', [DispCur.sym]), DispCur.amt(o.price)),
            if (o.addedWeight > 0) ...[
              Kv(tx('ذهب مضاف من المحل (غ)', 'ذهب مضاف من المحل (جم)'), tr('{0} · عيار {1}', [f2(o.addedWeight), o.addedKarat])),
              if (o.addedCharge > 0) Kv(tr('سعر الذهب المضاف {0}', [DispCur.sym]), DispCur.amt(o.addedCharge)),
            ],
            if (o.deposit > 0) Kv(upfrontLabel(true, DispCur.sym), DispCur.amt(o.deposit)),
          ] else ...[
            Kv(upfrontLabel(false, DispCur.sym), DispCur.amt(o.deposit)),
            if (o.price > 0) Kv(tr('السعر {0}', [DispCur.sym]), DispCur.amt(o.price)),
          ],
          if (books && o.paidInFull)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(tr('مدفوع بالكامل'), key: ValueKey('paidInFull-${o.id}'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ok)),
            )
          else if (books && o.settled)
            Kv(tr('عند التسليم'), o.debtId != null || (o.saleId != null && o.paidOnDelivery == 0 && o.remaining > 0) ? tr('على الحساب') : tr('مدفوع'), numeric: false)
          else if (o.total > 0)
            Kv(tx('باقي ${DispCur.sym}', tr('المتبقي {0}', [DispCur.sym])), DispCur.amt(o.remaining)),
          if (o.dueDate != null)
            MergeSemantics(
              child: Row(children: [
                Expanded(child: Text(tr('موعد التسليم'), style: TextStyle(fontSize: 14, color: late ? c.danger : c.label))),
                Text(
                  o.dueDate!,
                  textDirection: TextDirection.ltr,
                  style: numberStyle(c, size: 14, weight: FontWeight.w500).copyWith(color: late ? c.danger : c.value),
                ),
              ]),
            ),
          if (workshop != null) Kv(tr('الورشة'), workshop!, numeric: false),
          if (o.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: SmallText(o.note, size: 12)),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              if (!delivered) ...[
                Expanded(flex: 2, child: PillButton(label: nextStepLabel(o.status), small: true, onPressed: onNext)),
                const SizedBox(width: 8),
              ],
              if (onEdit != null) ...[
                Expanded(child: PillButton(label: tr('تعديل'), kind: BtnKind.ghost, small: true, onPressed: onEdit)),
                const SizedBox(width: 8),
              ],
              Expanded(child: PillButton(label: tr('حذف'), kind: BtnKind.danger, small: true, onPressed: onDelete)),
            ]),
          ),
        ],
      ),
    );
    return delivered ? Opacity(opacity: .55, child: card) : card;
  }
}

/// «+ طلب تفصيل» / «+ تصليح» form (also edits).
class OrderFormCard extends ConsumerStatefulWidget {
  const OrderFormCard({super.key, required this.kind, required this.editing, required this.workshops, required this.onClose});
  final OrderKind kind;
  final ShopOrder? editing;
  final List<Workshop> workshops;
  final VoidCallback onClose;
  @override
  ConsumerState<OrderFormCard> createState() => _OrderFormCardState();
}

class _OrderFormCardState extends ConsumerState<OrderFormCard> {
  bool get _repair => widget.kind == OrderKind.repair;
  String? _customerId, _workshopId, _due;
  late int _karat;
  final _title = TextEditingController();
  final _weight = TextEditingController();
  final _problem = TextEditingController();
  final _deposit = TextEditingController();
  final _price = TextEditingController();
  final _note = TextEditingController();

  /// The Saudi base: shop gold added to a repair, and what it is charged.
  final _addedWeight = TextEditingController();
  final _addedCharge = TextEditingController();
  late int _addedKarat;
  String _err = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final o = widget.editing;
    final int? k = o?.karat ?? ref.read(selKaratProvider);
    _karat = k != null && formKarats.contains(k) ? k : 21;
    _addedKarat = o?.addedKarat != null && formKarats.contains(o!.addedKarat) ? o.addedKarat! : _karat;
    if (o != null) {
      if (o.addedWeight > 0) _addedWeight.text = jsNum(o.addedWeight);
      if (o.addedCharge > 0) _addedCharge.text = LocalCur.input(o.addedCharge);
      _customerId = o.customerId;
      _workshopId = widget.workshops.any((w) => w.id == o.workshopId) ? o.workshopId : null;
      _due = o.dueDate;
      _title.text = o.title;
      _problem.text = o.problem;
      _note.text = o.note;
      if (o.weight > 0) _weight.text = jsNum(o.weight);
      if (o.deposit > 0) _deposit.text = LocalCur.input(o.deposit);
      if (o.price > 0) _price.text = LocalCur.input(o.price);
    }
  }

  @override
  void dispose() {
    for (final t in [_title, _weight, _problem, _deposit, _price, _note, _addedWeight, _addedCharge]) {
      t.dispose();
    }
    super.dispose();
  }

  double _opt(TextEditingController t) => t.text.trim().isEmpty ? 0 : parseNum(t.text);

  Future<void> _save() async {
    if (_busy || refuseHiddenWrite(context)) return;
    final weight = _opt(_weight), deposit = _opt(_deposit) / LocalCur.value(1), price = _opt(_price) / LocalCur.value(1);
    final books = _repair && HomeShop.saudi;
    final addedWeight = books ? _opt(_addedWeight) : 0.0, addedCharge = books ? _opt(_addedCharge) / LocalCur.value(1) : 0.0;
    final total = price + addedCharge;
    String? e;
    if (_title.text.trim().isEmpty) {
      e = _repair ? tx('اكتب اسم القطعة', 'أدخل اسم القطعة') : tx('اكتب طلب الزبون', 'أدخل تفاصيل الطلب');
    } else if (!(weight >= 0)) {
      e = tx('يجب أن يكون الوزن رقماً', 'يجب أن يكون الوزن رقماً');
    } else if (!(deposit >= 0) || !(price >= 0) || !(addedWeight >= 0) || !(addedCharge >= 0)) {
      e = tx('يجب أن تكون المبالغ أرقاماً', 'يجب أن تكون المبالغ أرقاماً');
    } else if (books && total > 0 && deposit > total + 0.005) {
      e = tr('المدفوع مقدماً أكبر من الأجرة');
    } else if (!books && price > 0 && deposit > price) {
      e = _repair ? tx('المدفوع سلف أكبر من الأجرة', 'المدفوع مقدماً أكبر من الأجرة') : tr('العربون أكبر من السعر');
    }
    if (e != null) {
      setState(() => _err = e!);
      return;
    }
    final old = widget.editing;
    final o = old == null
        ? ShopOrder.create(
            kind: widget.kind,
            date: ref.read(clockProvider).today(),
            title: _title.text,
            customerId: _customerId,
            karat: _karat,
            weight: weight,
            problem: _repair ? _problem.text : '',
            deposit: deposit,
            price: price,
            dueDate: _due,
            workshopId: _workshopId,
            note: _note.text.trim(),
            addedKarat: _addedKarat,
            addedWeight: addedWeight,
            addedCharge: addedCharge,
          )
        : old.copyWith(
            title: _title.text.trim(),
            customerId: () => _customerId,
            karat: () => _karat,
            weight: weight,
            problem: _repair ? _problem.text.trim() : '',
            deposit: deposit,
            price: price,
            dueDate: () => _due,
            workshopId: () => _workshopId,
            note: _note.text.trim(),
            addedKarat: () => addedWeight > 0 ? _addedKarat : null,
            addedWeight: addedWeight,
            addedCharge: addedCharge,
          );
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepoProvider).save(o);
    } on DataException catch (x) {
      if (mounted) {
        setState(() {
          _err = x.messageAr;
          _busy = false;
        });
      }
      return;
    }
    if (!mounted) return;
    showToast(context, tr('تم الحفظ ✓'));
    widget.onClose();
  }

  /// «دفع كامل» (the Saudi base): the customer pays everything upfront.
  Widget? _fullChip() {
    if (!HomeShop.saudi) return null;
    final price = _opt(_price), added = _repair ? _opt(_addedCharge) : 0.0;
    final total = price + added;
    final full = total > 0 && (_opt(_deposit) - total).abs() < 0.005;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ChoiceChip(
          key: const ValueKey('payFull'),
          label: Text(tr('دفع كامل'), style: const TextStyle(fontSize: 12)),
          selected: full,
          showCheckmark: false,
          visualDensity: VisualDensity.compact,
          shape: const StadiumBorder(),
          onSelected: total.isFinite && total > 0 ? (_) => setState(() => _deposit.text = jsNum((total * 100).round() / 100)) : null,
        ),
      ),
    );
  }

  Future<void> _pickDue() async {
    final today = ref.read(clockProvider).today();
    final last = '${int.parse(today.substring(0, 4)) + 3}${today.substring(4)}';
    final d = await pickDay(context, _due ?? today, last: last);
    if (d != null) setState(() => _due = d);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(displayCurrencyProvider, (_, _) {
      // Amounts typed in the old currency would be read as the new one.
      if (LocalCur.showcase) widget.onClose();
    });
    final c = context.shop;
    final r = _repair;
    final books = HomeShop.saudi;
    final editing = widget.editing != null;
    return GCard(
      semanticsLabel: r ? tx('نموذج التصليح', 'نموذج الإصلاح') : tr('نموذج طلب التفصيل'),
      title: r ? (editing ? tx('تعديل التصليح', 'تعديل طلب الإصلاح') : tx('تصليح جديد', 'طلب إصلاح جديد')) : (editing ? tr('تعديل طلب التفصيل') : tr('طلب تفصيل جديد')),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Field(
            label: tx('الزبون', 'العميل'),
            child: CustomerPickerField(value: _customerId, onChanged: (v) => setState(() => _customerId = v)),
          ),
          Field(
            label: r ? tr('القطعة') : tx('المطلوب', 'تفاصيل الطلب'),
            child: AppInput(key: const ValueKey('orderTitle'), controller: _title, semanticsLabel: r ? tr('القطعة') : tx('طلب الزبون', 'تفاصيل طلب العميل')),
          ),
          TwoCols(
            Field(
              label: r ? tx('الوزن (غ)', 'الوزن (جم)') : tx('الوزن التقريبي (غ)', 'الوزن التقريبي (جم)'),
              child: AppInput(controller: _weight, numeric: true, semanticsLabel: tx('الوزن بالغرام', 'الوزن بالجرام')),
            ),
            Field(
              label: tr('العيار'),
              child: SelectBox<int>(
                value: _karat,
                numeric: true,
                semanticsLabel: tr('العيار'),
                items: [for (final k in formKarats) (k, '$k')],
                onChanged: (k) => setState(() => _karat = k),
              ),
            ),
          ),
          if (r) Field(label: tr('المشكلة'), child: AppInput(controller: _problem, semanticsLabel: tr('المشكلة'))),
          if (r && books) ...[
            // Shop gold put into the repair: it leaves the stock and is
            // charged on top of the fee.
            TwoCols(
              Field(
                label: tx('ذهب مضاف من المحل (غ)', 'ذهب مضاف من المحل (جم)'),
                child: AppInput(key: const ValueKey('addedWeight'), controller: _addedWeight, numeric: true, hint: tr('اختياري'), onChanged: (_) => setState(() {}), semanticsLabel: tx('ذهب مضاف من المحل بالغرام', 'ذهب مضاف من المحل بالجرام')),
              ),
              Field(
                label: tr('عيار الذهب المضاف'),
                child: SelectBox<int>(
                  value: _addedKarat,
                  numeric: true,
                  semanticsLabel: tr('عيار الذهب المضاف'),
                  items: [for (final k in formKarats) (k, '$k')],
                  onChanged: (k) => setState(() => _addedKarat = k),
                ),
              ),
            ),
            if (_opt(_addedWeight) > 0)
              Field(
                label: tr('سعر الذهب المضاف {0}', [LocalCur.sym]),
                child: AppInput(key: const ValueKey('addedCharge'), controller: _addedCharge, numeric: true, onChanged: (_) => setState(() {}), semanticsLabel: tr('سعر الذهب المضاف {0}', [LocalCur.nameAr])),
              ),
          ],
          if (r)
            TwoCols(
              Field(label: tr('الأجرة {0}', [LocalCur.sym]), child: AppInput(controller: _price, numeric: true, onChanged: books ? (_) => setState(() {}) : null, semanticsLabel: tr('الأجرة {0}', [LocalCur.nameAr]))),
              Field(label: upfrontLabel(true, LocalCur.sym), below: _fullChip(), child: AppInput(key: const ValueKey('orderDeposit'), controller: _deposit, numeric: true, semanticsLabel: upfrontLabel(true, LocalCur.nameAr))),
            )
          else
            TwoCols(
              Field(label: upfrontLabel(false, LocalCur.sym), below: _fullChip(), child: AppInput(key: const ValueKey('orderDeposit'), controller: _deposit, numeric: true, semanticsLabel: upfrontLabel(false, LocalCur.nameAr))),
              Field(
                label: tx('السعر المتفق ${LocalCur.sym} (اختياري)', tr('السعر المتفق عليه {0} (اختياري)', [LocalCur.sym])),
                child: AppInput(controller: _price, numeric: true, onChanged: books ? (_) => setState(() {}) : null, semanticsLabel: tx('السعر المتفق ${LocalCur.nameAr}', tr('السعر المتفق عليه {0}', [LocalCur.nameAr]))),
              ),
            ),
          TwoCols(
            Field(
              label: tr('موعد التسليم'),
              below: _due == null
                  ? null
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton(
                        onPressed: () => setState(() => _due = null),
                        child: Text(tx('بلا موعد', 'دون موعد'), style: TextStyle(fontSize: 12, color: c.primaryPress)),
                      ),
                    ),
              child: PickerBox(
                text: _due ?? '—',
                icon: Icons.calendar_today_outlined,
                semanticsLabel: tr('موعد التسليم'),
                onTap: _pickDue,
              ),
            ),
            Field(
              label: tr('الورشة (اختياري)'),
              child: SelectBox<String?>(
                value: _workshopId,
                semanticsLabel: tr('الورشة'),
                items: [(null, tr('— بدون —')), for (final w in widget.workshops) (w.id, w.name)],
                onChanged: (v) => setState(() => _workshopId = v),
              ),
            ),
          ),
          Field(label: tr('ملاحظة'), child: AppInput(controller: _note, semanticsLabel: tr('ملاحظة'))),
          ErrText(_err),
          TwoCols(
            PillButton(key: const ValueKey('orderSave'), label: tr('حفظ'), onPressed: _busy ? null : _save),
            PillButton(label: tr('إلغاء'), kind: BtnKind.ghost, onPressed: widget.onClose),
          ),
        ],
      ),
    );
  }
}

/// Example cards for a locked «التفصيل» / «التصليح» (faded by [LockedLook]).
class OrdersLook extends StatelessWidget {
  const OrdersLook({super.key, required this.kind});
  final OrderKind kind;

  @override
  Widget build(BuildContext context) {
    final r = kind == OrderKind.repair;
    final examples = r
        ? [
            ShopOrder(id: 'x1', kind: OrderKind.repair, date: '2026-11-01', title: tr('خاتم'), karat: 21, weight: 4.2, problem: tr('تصغير قياس'), price: 10, deposit: 5, dueDate: '2026-11-08', status: OrderStatus.atWorkshop),
            ShopOrder(id: 'x2', kind: OrderKind.repair, date: '2026-10-28', title: tx('سلسال', 'سلسلة'), karat: 18, weight: 6.1, problem: tr('قفل مكسور'), price: 6, dueDate: '2026-11-02', status: OrderStatus.ready),
          ]
        : [
            ShopOrder(id: 'x1', kind: OrderKind.custom, date: '2026-11-01', title: tx('خاتم باسم', 'خاتم منقوش باسم'), karat: 21, weight: 5, deposit: 100, price: 450, dueDate: '2026-11-12', status: OrderStatus.atWorkshop),
            ShopOrder(id: 'x2', kind: OrderKind.custom, date: '2026-10-25', title: tx('إسوارة محفورة', 'أسورة محفورة'), karat: 18, weight: 12, deposit: 200, dueDate: '2026-11-20'),
          ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(tiles: [
          StatTile(label: r ? tx('تصليحات مفتوحة', 'طلبات إصلاح مفتوحة') : tr('طلبات مفتوحة'), value: '2'),
          StatTile(label: tx('المتبقي على الزبائن ${DispCur.sym}', tr('المتبقي على العملاء {0}', [DispCur.sym])), value: DispCur.amt(r ? 6 : 350)),
        ]),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: PillButton(label: r ? tx('+ تصليح', '+ طلب إصلاح') : tr('+ طلب تفصيل'), onPressed: () {}),
        ),
        for (final o in examples)
          OrderCard(
            order: o,
            customer: r ? tr('أبو محمد') : tr('أم خالد'),
            workshop: o.status == OrderStatus.atWorkshop ? tr('ورشة النور') : null,
            today: '2026-11-05',
            onNext: () {},
            onEdit: () {},
            onDelete: () {},
          ),
      ],
    );
  }
}
