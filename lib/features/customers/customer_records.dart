/// Editing one sale / purchase of a customer, and deleting the customer with
/// all their records.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart';

import '../sales/widgets/karat_box.dart';
import '../settings/widgets/kit.dart';

/// Strong confirm, then deletes the customer and everything of theirs.
Future<bool> confirmDeleteCustomer(BuildContext context, WidgetRef ref, Customer cust, {required int sales, required int purchases}) async {
  final ok = await confirmDialog(
    context,
    title: tx('حذف الزبون نهائياً', 'حذف العميل نهائياً'),
    message:
        tx('سيُحذف «${cust.name}» مع جميع سجلاته: ${fCount(sales)} عملية بيع، ${fCount(purchases)} عملية شراء، وكل مستحقاته ودفعاته.\n\nلا يمكن التراجع عن هذه العملية.', tr('سيتم حذف «{0}» وجميع سجلاته: {1} عملية بيع، {2} عملية شراء، وجميع مستحقاته ودفعاته.\n\nلا يمكن التراجع عن هذه العملية.', [cust.name, fCount(sales), fCount(purchases)])),
    confirmLabel: tx('احذف نهائياً', 'حذف نهائي'),
    danger: true,
  );
  if (!ok || !context.mounted) return false;
  final again = await confirmDialog(
    context,
    title: tx('هل أنت متأكد؟', 'هل أنت متأكد؟'),
    message: tx('آخر تأكيد: حذف ${cust.name} وكل سجلاته بدون رجعة.', tr('التأكيد الأخير: حذف {0} وجميع سجلاته نهائياً دون إمكانية التراجع.', [cust.name])),
    confirmLabel: tx('نعم، احذف', 'نعم، حذف'),
    danger: true,
  );
  if (!again || !context.mounted) return false;
  try {
    await ref.read(customersRepoProvider).deleteWithRecords(cust.id);
    return true;
  } on DataException catch (e) {
    if (context.mounted) showToast(context, e.messageAr);
    return false;
  }
}

Future<void> showEditSaleRecord(BuildContext context, Sale s) => showShopSheet<void>(context, (_) => _RecordForm(sale: s));

Future<void> showEditPurchaseRecord(BuildContext context, Purchase p) => showShopSheet<void>(context, (_) => _RecordForm(purchase: p));

/// Weight, karat, price ($/g), date and note of one record.
class _RecordForm extends ConsumerStatefulWidget {
  const _RecordForm({this.sale, this.purchase});
  final Sale? sale;
  final Purchase? purchase;
  @override
  ConsumerState<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends ConsumerState<_RecordForm> {
  late final _isSale = widget.sale != null;
  late String _date = widget.sale?.date ?? widget.purchase!.date;
  late final int _saved = widget.sale?.karat ?? widget.purchase!.karat;
  late int _karat = _saved;
  late final _weight = TextEditingController(text: _n(widget.sale?.weight ?? widget.purchase!.weight));
  late final _price = TextEditingController(text: LocalCur.input(widget.sale?.price ?? widget.purchase!.price));
  late final _note = TextEditingController(text: widget.sale?.note ?? widget.purchase!.note);
  bool _busy = false;
  String? _error;

  static String _n(double v) => v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _weight.dispose();
    _price.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (refuseHiddenWrite(context)) return;
    final w = parseNum(_weight.text), p = LocalCur.parse(_price.text);
    if (!(w > 0)) return setState(() => _error = tr('أدخل الوزن'));
    if (!(p > 0)) return setState(() => _error = tx('أدخل سعر الغرام', 'أدخل سعر الجرام'));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_isSale) {
        await ref.read(salesRepoProvider).update(widget.sale!.copyWith(date: _date, karat: _karat, weight: w, price: p, note: _note.text.trim()));
      } else {
        final x = widget.purchase!;
        await ref.read(purchasesRepoProvider).update(
          x.copyWith(date: _date, karat: _karat, weight: w, price: p, total: purchaseTotal(p, w), note: _note.text.trim()),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      showToast(context, tx('حُفظ التعديل ✓', 'تم حفظ التعديل ✓'));
    } on DataException catch (e) {
      if (mounted) setState(() => _error = e.messageAr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTitle(_isSale ? tr('تعديل عملية بيع') : tr('تعديل عملية شراء')),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Seg<int>(
          key: const ValueKey('recKarat'),
          options: [for (final k in karatChoices(ref.watch(karatsEnabledProvider), _saved)) (k, '$k')],
          value: _karat,
          locked: _isSale ? (lockedKarats(ref.watch(karatsEnabledProvider))..remove(_saved)) : const {},
          onLocked: (_) => showToast(context, karatLockedMessage),
          onChanged: (k) => setState(() => _karat = k),
        ),
      ),
      LabeledField(label: tx('الوزن (غ)', 'الوزن (جم)'), controller: _weight, numeric: true, fieldKey: const ValueKey('recWeight')),
      LabeledField(label: _isSale ? tx('سعر غرام الدهب ${LocalCur.sym} (الأساس)', tr('سعر جرام الذهب {0} (الأساس)', [LocalCur.sym])) : tx('سعر غرام الشراء ${LocalCur.sym}', tr('سعر جرام الشراء {0}', [LocalCur.sym])), controller: _price, numeric: true, fieldKey: const ValueKey('recPrice')),
      DateField(label: tr('التاريخ'), value: _date, onChanged: (v) => setState(() => _date = v)),
      LabeledField(label: tr('ملاحظة'), controller: _note, fieldKey: const ValueKey('recNote')),
      ErrorLine(_error),
      PillButton(_busy ? tx('جارٍ الحفظ…', 'جارٍ الحفظ…') : tr('حفظ'), key: const ValueKey('recSave'), block: true, onPressed: _busy ? null : _save),
    ],
  );
}
