/// «تسليم للعميل» on the Saudi base: what is delivered, what was paid upfront,
/// what is left, and whether the rest is paid now or goes on the customer's
/// account. A custom order records its sale here (see `workshop_books.dart`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gold_shop_app/core/theme/app_theme.dart';
import 'package:gold_shop_app/core/widgets/display_currency.dart';
import 'package:gold_shop_app/core/widgets/number_mask.dart' show refuseHiddenWrite;
import 'package:gold_shop_app/data/data.dart';
import 'package:gold_shop_app/features/sales/sales_providers.dart' show customersProvider;
import 'package:gold_shop_app/features/sales/widgets/sale_form.dart' show formKarats;
import 'package:gold_shop_app/features/sales/widgets/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'workshop_books.dart';

/// Opens the sheet; true once delivered.
Future<bool> showDeliverySheet(BuildContext context, ShopOrder order) async {
  final repair = order.kind == OrderKind.repair;
  final done = await showAppSheet<bool>(
    context,
    title: repair ? tx('تسليم التصليح', 'تسليم الإصلاح') : tr('تسليم الطلب'),
    builder: (_) => OrderDeliverySheet(order: order),
  );
  return done ?? false;
}

class OrderDeliverySheet extends ConsumerStatefulWidget {
  const OrderDeliverySheet({super.key, required this.order, this.onDone});
  final ShopOrder order;

  /// Called instead of closing the sheet (previews and tests).
  final VoidCallback? onDone;

  @override
  ConsumerState<OrderDeliverySheet> createState() => _OrderDeliverySheetState();
}

class _OrderDeliverySheetState extends ConsumerState<OrderDeliverySheet> {
  ShopOrder get _o => widget.order;
  bool get _custom => _o.kind == OrderKind.custom;
  late int _karat = _o.karat != null && formKarats.contains(_o.karat) ? _o.karat! : 21;
  late final _weight = TextEditingController(text: _o.weight > 0 ? jsNum(_o.weight) : '');
  late final _price = TextEditingController(text: _o.price > 0 ? LocalCur.input(_o.price) : '');
  DeliveryPay _pay = DeliveryPay.now;
  String _err = '';
  bool _busy = false;

  @override
  void dispose() {
    _weight.dispose();
    _price.dispose();
    super.dispose();
  }

  double get _total {
    if (!_custom) return _o.total;
    final t = _price.text.trim();
    return t.isEmpty ? 0 : parseNum(t) / LocalCur.value(1);
  }

  Future<void> _deliver() async {
    if (_busy || refuseHiddenWrite(context)) return;
    setState(() {
      _busy = true;
      _err = '';
    });
    final ps = ref.read(pricesStateProvider).value;
    final pick = ref.read(shopSettingsProvider).value?.pricePick ?? Side.sell;
    try {
      await deliverOrder(
        order: _o,
        today: ref.read(clockProvider).today(),
        pay: _pay,
        sales: ref.read(salesRepoProvider),
        customers: ref.read(customersRepoProvider),
        orders: ref.read(ordersRepoProvider),
        branches: ref.read(branchesProvider),
        karat: _custom ? _karat : null,
        weight: _custom ? parseNum(_weight.text) : null,
        price: _custom ? _total : null,
        basePerGram: _custom ? ps?.usdPerGram(_karat, pick) : null,
      );
    } on DataException catch (e) {
      if (mounted) {
        setState(() {
          _err = e.messageAr;
          _busy = false;
        });
      }
      return;
    }
    if (!mounted) return;
    showToast(context, '${OrderStatus.delivered.label} ✓');
    if (widget.onDone != null) {
      widget.onDone!();
    } else {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.shop;
    final names = {for (final x in ref.watch(customersProvider).value ?? const <Customer>[]) x.id: x.name};
    final total = _total, deposit = _o.deposit;
    final rest = total > deposit ? total - deposit : 0.0;
    final valid = total.isFinite;
    String money(double usd) => DispCur.amt(usd);
    return Column(
      key: const ValueKey('deliverySheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_o.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.text)),
        Kv(tx('الزبون', 'العميل'), _o.customerId == null ? '—' : names[_o.customerId] ?? '—', numeric: false),
        const SizedBox(height: 8),
        if (_custom) ...[
          TwoCols(
            Field(
              label: tx('الوزن المسلَّم (غ)', 'الوزن المسلَّم (جم)'),
              child: AppInput(key: const ValueKey('deliverWeight'), controller: _weight, numeric: true, semanticsLabel: tx('الوزن المسلَّم بالغرام', 'الوزن المسلَّم بالجرام')),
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
          Field(
            label: tr('السعر المتفق عليه {0}', [LocalCur.sym]),
            child: AppInput(key: const ValueKey('deliverPrice'), controller: _price, numeric: true, onChanged: (_) => setState(() {}), semanticsLabel: tr('السعر المتفق عليه {0}', [LocalCur.nameAr])),
          ),
        ] else ...[
          Kv(tr('الأجرة {0}', [DispCur.sym]), money(_o.price)),
          if (_o.addedWeight > 0) ...[
            Kv(tx('ذهب مضاف من المحل (غ)', 'ذهب مضاف من المحل (جم)'), tr('{0} · عيار {1}', [f2(_o.addedWeight), _o.addedKarat])),
            Kv(tr('سعر الذهب المضاف {0}', [DispCur.sym]), money(_o.addedCharge)),
          ],
        ],
        Container(
          margin: const EdgeInsets.only(top: 4, bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: c.soft, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.line, width: .5)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Kv(tr('المجموع {0}', [DispCur.sym]), valid ? money(total) : '—'),
              Kv(tr('− المدفوع مقدماً {0}', [DispCur.sym]), money(deposit)),
              Divider(color: c.line, height: 14),
              if (valid && total > 0 && deposit >= total)
                Text(tr('مدفوع بالكامل'), key: const ValueKey('deliverPaidInFull'), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700, color: c.ok))
              else
                Kv(tr('المتبقي {0}', [DispCur.sym]), valid ? money(rest) : '—'),
            ],
          ),
        ),
        if (valid && rest > 0) ...[
          Text(tr('المتبقي'), style: TextStyle(fontSize: 13, color: c.label)),
          const SizedBox(height: 6),
          SegControl<DeliveryPay>(
            key: const ValueKey('deliverPay'),
            options: [(DeliveryPay.now, tr('مدفوع الآن')), (DeliveryPay.onAccount, tr('على الحساب'))],
            selected: _pay,
            onChanged: (v) => setState(() => _pay = v),
          ),
          const SizedBox(height: 6),
          SmallText(
            _pay == DeliveryPay.now
                ? tr('يدخل الصندوق اليوم نقداً')
                : (_o.customerId == null ? tx('اختر الزبون في الطلب أولاً', 'اختر العميل في الطلب أولاً') : tx('يُسجَّل ديناً على الزبون', 'يُسجَّل مستحقاً على العميل')),
            size: 12,
          ),
          const SizedBox(height: 10),
        ],
        SmallText(
          _custom
              ? tx('يُسجَّل بيع بالوزن والعيار المسلَّمين، وينزل المخزون بنفس الوزن. المدفوع مقدماً جزء من البيع ولا يُحسب مرتين.', 'تُسجَّل عملية بيع بالوزن والعيار المسلَّمين، وينخفض المخزون بنفس الوزن. المدفوع مقدماً جزء من البيع ولا يُحسب مرتين.')
              : tx('قطعة الزبون لا تدخل المخزون. الأجرة تدخل الصندوق.', 'قطعة العميل لا تدخل المخزون. الأجرة تدخل الصندوق.'),
          size: 12,
        ),
        ErrText(_err),
        const SizedBox(height: 8),
        PillButton(key: const ValueKey('deliverConfirm'), label: tx('تسلّم', 'تم التسليم'), onPressed: _busy ? null : _deliver),
      ],
    );
  }
}
